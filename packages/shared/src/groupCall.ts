import { doc, getDoc } from 'firebase/firestore';
import { onValue, push, ref, remove, set } from 'firebase/database';
import { decodeCallSignal, flattenIceCandidate } from './callSignaling';
import { getDb, getRtdb } from './firebaseConfig';
import { getIceServers } from './iceServers';

/**
 * `failed`: their device and this one can't reach each other.
 * `older_app`: their FamilyLine is too old to talk with anyone but the caller.
 */
export type CallPersonState = 'connecting' | 'connected' | 'failed' | 'older_app';

/** Someone else on a family call. */
export interface CallPerson {
  uid: string;
  name: string;
  state: CallPersonState;
  cameraOn: boolean;
  stream: MediaStream | null;
}

/** How long a new app takes, at most, to say that it can talk with everyone. */
const NEW_APP_ANSWER_MS = 12_000;
const CONNECT_TIMEOUT_MS = 40_000;

/** Keeps three pictures going out at once within what mobile data can carry. */
const VIDEO_BITS_PER_SECOND = 400_000;

interface Person {
  uid: string;
  name: string;
  /** Their own call, which only the caller knows. */
  callId?: string;
  path: string;
  link: CallLink;
  joins: boolean;
  isOlderApp: boolean;
  stop: () => void;
}

const write = (path: string, value: unknown) => {
  set(ref(getRtdb(), `calls/${path}`), value).catch((err) =>
    console.error('[group call] write failed', err)
  );
};

/**
 * The other people on a family call. Every device is connected to every other
 * one. How they find each other is described in the app's `group_call.dart`,
 * which this must match.
 */
export class GroupCall {
  private people = new Map<string, Person>();
  private stopFollowing: () => void = () => undefined;
  private closed = false;

  constructor(
    private readonly uid: string,
    private readonly microphone: MediaStream,
    private camera: MediaStreamTrack | null,
    private readonly onChanged: (people: CallPerson[]) => void,
    /** Whether people who answer start with their camera on. Older apps don't say. */
    private readonly isVideoCall = false
  ) {}

  /** The caller's side: connects someone who answered, and introduces them. */
  add({ callId, uid, name }: { callId: string; uid: string; name: string }) {
    if (this.closed || this.people.has(uid)) return;
    const person = this.connect({ uid, name, path: callId, relayCall: callId, starts: true });
    person.callId = callId;
    person.link.peerCameraOn = this.isVideoCall;
    const stopListening = onValue(
      ref(getRtdb(), `calls/${callId}/group/${uid}`),
      (snapshot) => {
        if (snapshot.val() !== true || person.joins) return;
        person.joins = true;
        this.changed();
        this.introduce(person);
      },
      (err) => console.error('[group call] listener failed', err)
    );
    const timer = setTimeout(() => {
      person.isOlderApp = !person.joins;
      this.changed();
    }, NEW_APP_ANSWER_MS);
    person.stop = () => {
      stopListening();
      clearTimeout(timer);
    };
    this.changed();
  }

  private introduce(person: Person) {
    this.people.forEach((other) => {
      if (other === person || !other.joins) return;
      const call = crypto.randomUUID();
      write(`${other.callId}/people/${person.uid}`, { name: person.name, call, starts: true });
      write(`${person.callId}/people/${other.uid}`, { name: other.name, call, starts: false });
    });
  }

  /** Someone hung up. */
  remove(uid: string) {
    const person = this.people.get(uid);
    if (!person) return;
    this.drop(person);
    this.people.forEach((other) => {
      if (other.callId) write(`${other.callId}/people/${uid}`, null);
    });
    this.changed();
  }

  /** Everyone else's side: connects to the people the caller names. */
  async join(callId: string) {
    let blocked: string[];
    try {
      const user = await getDoc(doc(getDb(), 'users', this.uid));
      blocked = Object.keys(user.data()?.blockedPeople ?? {});
    } catch (err) {
      // Without the list, better to hear only the caller.
      console.error('[group call] could not check blocked people', err);
      return;
    }
    if (this.closed) return;
    write(`${callId}/group/${this.uid}`, true);
    this.stopFollowing = onValue(
      ref(getRtdb(), `calls/${callId}/people`),
      (snapshot) => this.follow(callId, snapshot.val(), blocked),
      (err) => console.error('[group call] listener failed', err)
    );
  }

  private follow(callId: string, value: unknown, blocked: string[]) {
    const named = new Map(
      Object.entries((value ?? {}) as Record<string, Record<string, unknown>>).filter(
        ([uid, entry]) =>
          uid !== this.uid &&
          !blocked.includes(uid) &&
          typeof entry?.name === 'string' &&
          typeof entry.call === 'string'
      )
    );
    this.people.forEach((person) => {
      if (named.get(person.uid)?.call !== person.path) this.drop(person);
    });
    named.forEach((entry, uid) => {
      if (this.people.has(uid)) return;
      const starts = entry.starts === true;
      this.connect({
        uid,
        name: entry.name as string,
        path: entry.call as string,
        relayCall: callId,
        starts,
        creates: starts,
      });
    });
    this.changed();
  }

  private connect({
    uid,
    name,
    path,
    relayCall,
    starts,
    creates = false,
  }: {
    uid: string;
    name: string;
    path: string;
    relayCall: string;
    starts: boolean;
    creates?: boolean;
  }): Person {
    const link = new CallLink({
      path: `calls/${path}`,
      uid: this.uid,
      peerUid: uid,
      starts,
      creates,
      microphone: this.microphone,
      camera: this.camera,
      onChanged: () => this.changed(),
    });
    const person: Person = {
      uid,
      name,
      path,
      link,
      joins: false,
      isOlderApp: false,
      stop: () => undefined,
    };
    this.people.set(uid, person);
    void link.open(getIceServers(relayCall));
    return person;
  }

  private drop(person: Person) {
    this.people.delete(person.uid);
    person.stop();
    person.link.close();
  }

  /** Shows this person's camera to everyone, or stops. */
  async setCamera(track: MediaStreamTrack | null) {
    this.camera = track;
    await Promise.all(Array.from(this.people.values(), (person) => person.link.setCamera(track)));
  }

  close() {
    if (this.closed) return;
    this.closed = true;
    this.stopFollowing();
    this.people.forEach((person) => this.drop(person));
  }

  private changed() {
    if (this.closed) return;
    this.onChanged(
      Array.from(this.people.values(), ({ uid, name, link, joins, isOlderApp }) => ({
        uid,
        name,
        state: isOlderApp && !joins && link.state === 'connected' ? 'older_app' : link.state,
        cameraOn: link.peerCameraOn,
        stream: link.stream,
      }))
    );
  }
}

interface CallLinkOptions {
  path: string;
  uid: string;
  peerUid: string;
  starts: boolean;
  /** Whether this side also has to name who may use `path`. */
  creates: boolean;
  microphone: MediaStream;
  camera: MediaStreamTrack | null;
  onChanged: () => void;
}

/** A connection to one other person, with a microphone and camera it doesn't own. */
class CallLink {
  state: Exclude<CallPersonState, 'older_app'> = 'connecting';
  peerCameraOn = false;
  stream: MediaStream | null = null;

  private pc: RTCPeerConnection | null = null;
  private videoSender: RTCRtpSender | null = null;
  private camera: MediaStreamTrack | null;
  private stops: (() => void)[] = [];
  private seen = new Set<string>();
  private waitingForDescription: RTCIceCandidateInit[] = [];
  private waitingToSend: RTCIceCandidate[] = [];
  private described = false;
  private canAddCandidates = false;
  private maySend = false;
  private closed = false;

  constructor(private readonly options: CallLinkOptions) {
    this.camera = options.camera;
  }

  async open(iceServers: Promise<RTCIceServer[]>) {
    const { path, uid, peerUid, starts, creates, microphone } = this.options;
    const giveUp = setTimeout(() => {
      if (this.state === 'connecting') this.setState('failed');
    }, CONNECT_TIMEOUT_MS);
    this.stops.push(() => clearTimeout(giveUp));
    try {
      const servers = await iceServers;
      if (this.closed) return;
      const pc = new RTCPeerConnection({ iceServers: servers });
      this.pc = pc;
      pc.onicecandidate = ({ candidate }) => {
        if (!candidate?.candidate) return;
        if (this.maySend) this.sendCandidate(candidate);
        else this.waitingToSend.push(candidate);
      };
      pc.ontrack = ({ streams }) => {
        if (!streams[0]) return;
        this.stream = streams[0];
        this.changed();
      };
      pc.oniceconnectionstatechange = () => {
        if (['connected', 'completed'].includes(pc.iceConnectionState)) this.setState('connected');
        if (pc.iceConnectionState === 'failed') this.setState('failed');
      };
      microphone.getAudioTracks().forEach((track) => pc.addTrack(track, microphone));
      if (this.camera) {
        this.videoSender = pc.addTrack(this.camera, microphone);
      } else if (starts) {
        this.videoSender = pc.addTransceiver('video', {
          direction: 'sendrecv',
          streams: [microphone],
        }).sender;
      }
      if (starts) {
        if (creates) {
          await set(ref(getRtdb(), `${path}/participants`), { [uid]: true, [peerUid]: true });
        }
        this.watch('answer', (value) => this.describe(value));
        await pc.setLocalDescription(await pc.createOffer());
        await this.send('offer');
      } else {
        this.watch('offer', (value) => this.describe(value));
      }
      this.watch(`candidates/${peerUid}`, (value) => this.addCandidates(value));
      this.watch(`camera/${peerUid}`, (value) => {
        this.peerCameraOn = value === true;
        this.changed();
      });
    } catch (err) {
      if (this.closed) return;
      console.error('[group call] could not connect', err);
      this.setState('failed');
    }
  }

  private changed() {
    if (!this.closed) this.options.onChanged();
  }

  private setState(next: CallLink['state']) {
    if (this.closed || this.state === next) return;
    this.state = next;
    if (next === 'connected') void this.limitVideo();
    this.changed();
  }

  private async limitVideo() {
    try {
      const parameters = this.videoSender?.getParameters();
      if (!parameters?.encodings?.length) return;
      parameters.encodings.forEach((encoding) => {
        encoding.maxBitrate = VIDEO_BITS_PER_SECOND;
      });
      await this.videoSender?.setParameters(parameters);
    } catch (err) {
      console.warn('[group call] could not limit video', err);
    }
  }

  private watch(what: string, use: (value: unknown) => void | Promise<void>) {
    if (this.closed) return;
    this.stops.push(
      onValue(
        ref(getRtdb(), `${this.options.path}/${what}`),
        async (snapshot) => {
          if (this.closed || snapshot.val() === null) return;
          try {
            await use(snapshot.val());
          } catch (err) {
            if (!this.closed) console.error(`[group call] ${what} failed`, err);
          }
        },
        (err) => console.error(`[group call] listening to ${what} failed`, err)
      )
    );
  }

  private async describe(value: unknown) {
    const description = decodeCallSignal(value) as RTCSessionDescriptionInit | null;
    const { pc } = this;
    if (!pc || !description || this.described) return;
    this.described = true;
    await pc.setRemoteDescription(description);
    if (!this.options.starts) {
      await this.acceptVideoLine(pc);
      await pc.setLocalDescription(await pc.createAnswer());
      await this.send('answer');
    }
    this.canAddCandidates = true;
    await Promise.all(this.waitingForDescription.splice(0).map((c) => pc.addIceCandidate(c)));
  }

  /** Answers with room for this person's camera, on or off. */
  private async acceptVideoLine(pc: RTCPeerConnection) {
    if (this.videoSender) return;
    const video = pc.getTransceivers().find((item) => item.receiver.track.kind === 'video');
    if (!video) return;
    video.direction = 'sendrecv';
    video.sender.setStreams?.(this.options.microphone);
    this.videoSender = video.sender;
    // The camera may have come on while this was being set up.
    if (this.camera) await video.sender.replaceTrack(this.camera);
  }

  private async addCandidates(value: unknown) {
    await Promise.all(
      Object.entries(value as Record<string, unknown>).map(async ([key, raw]) => {
        if (this.seen.has(key)) return;
        this.seen.add(key);
        const ice = flattenIceCandidate(decodeCallSignal(raw));
        if (!ice) return;
        if (this.canAddCandidates) await this.pc?.addIceCandidate(ice);
        else this.waitingForDescription.push(ice);
      })
    );
  }

  private async send(what: 'offer' | 'answer') {
    const { type, sdp } = this.pc!.localDescription!;
    await set(ref(getRtdb(), `${this.options.path}/${what}`), JSON.stringify({ type, sdp }));
    this.maySend = true;
    this.waitingToSend.splice(0).forEach((candidate) => this.sendCandidate(candidate));
    this.announceCamera();
  }

  private sendCandidate({ candidate, sdpMid, sdpMLineIndex }: RTCIceCandidate) {
    const { path, uid } = this.options;
    set(
      push(ref(getRtdb(), `${path}/candidates/${uid}`)),
      JSON.stringify({ candidate, sdpMid, sdpMLineIndex })
    ).catch((err) => console.error('[group call] candidate not sent', err));
  }

  private announceCamera() {
    const { path, uid } = this.options;
    set(ref(getRtdb(), `${path}/camera/${uid}`), this.camera !== null).catch((err) =>
      console.error('[group call] could not announce camera', err)
    );
  }

  async setCamera(track: MediaStreamTrack | null) {
    this.camera = track;
    try {
      await this.videoSender?.replaceTrack(track);
      if (!this.closed && this.maySend) this.announceCamera();
    } catch (err) {
      console.error('[group call] could not switch camera', err);
    }
  }

  close() {
    if (this.closed) return;
    this.closed = true;
    this.stops.forEach((stop) => stop());
    this.pc?.close();
    this.pc = null;
    // The two devices made this place for themselves, so clear it away. The
    // other one may have done so already.
    remove(ref(getRtdb(), this.options.path)).catch(() => undefined);
  }
}
