import 'dart:async';
import 'dart:convert';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:uuid/uuid.dart';

import 'call_diagnostics.dart';
import 'call_relay.dart';
import 'call_signaling.dart';

/// How well this phone can hear and see someone else on a family call.
enum CallPersonState {
  connecting,
  connected,

  /// Their phone and this one can't reach each other.
  failed,

  /// Their FamilyLine is too old to talk with anyone but the caller.
  olderApp,
}

/// Someone else on a family call.
@immutable
class CallPerson {
  const CallPerson({
    required this.uid,
    required this.name,
    this.state = CallPersonState.connecting,
    this.cameraOn = false,
    this.stream,
  });

  final String uid;
  final String name;
  final CallPersonState state;
  final bool cameraOn;
  final MediaStream? stream;
}

/// How long a new app takes, at most, to say that it can talk with everyone.
const _newAppAnswerTime = Duration(seconds: 12);

/// Keeps three pictures going out at once within what mobile data can carry.
const _videoBitsPerSecond = 400000;

/// The other people on a family call.
///
/// Every phone is connected to every other phone. The caller is connected to
/// each person at `calls/{their call}/`, as in a call between two people, and
/// tells them who else is there:
///
/// * `calls/{their call}/group/{uid}`: written by someone whose app can talk
///   with more people than the caller.
/// * `calls/{their call}/people/{uid}`: written by the caller, one for each
///   other person: `{name, call, starts}`. Those two connect to each other at
///   `calls/{call}/`, and the one with `starts` makes the offer.
class GroupCall {
  GroupCall({
    required this.rtdb,
    required this.uid,
    required this.microphone,
    required this.onChanged,
    MediaStreamTrack? camera,
    this.blocked = const {},
    this.isVideoCall = false,
  }) : _camera = camera;

  final FirebaseDatabase rtdb;
  final String uid;
  final MediaStream microphone;
  final void Function(List<CallPerson> people) onChanged;

  /// People this person has blocked are never connected.
  final Set<String> blocked;

  /// Whether people who answer start with their camera on. Older apps don't say.
  final bool isVideoCall;
  MediaStreamTrack? _camera;
  final _people = <String, _Person>{};
  StreamSubscription<DatabaseEvent>? _peopleSub;
  bool _closed = false;

  List<CallPerson> get people => [for (final p in _people.values) p.shown];

  DatabaseReference _ref(String path) => rtdb.ref('calls/$path');

  // --- The caller's side ---

  /// Connects someone who has just answered at [callId], and introduces them
  /// to everyone else on the call.
  void add({required String callId, required String uid, required String name}) {
    if (_closed || _people.containsKey(uid)) return;
    final person = _people[uid] = _Person(uid: uid, name: name, callId: callId);
    _connect(person, path: callId, relayCall: callId, starts: true);
    person.link!.peerCameraOn = isVideoCall;
    person.groupSub = _ref('$callId/group/$uid').onValue.listen(
      (event) {
        if (event.snapshot.value != true || person.joins) return;
        person.joins = true;
        _changed();
        _introduce(person);
      },
      onError: (Object e) => _log('group flag of $callId: $e'),
    );
    person.olderAppTimer = Timer(_newAppAnswerTime, () {
      if (person.joins) return;
      person.isOlderApp = true;
      _changed();
    });
    _changed();
  }

  void _introduce(_Person person) {
    for (final other in _people.values) {
      if (identical(other, person) || !other.joins) continue;
      final call = const Uuid().v4();
      _tell(other, person, call: call, starts: true);
      _tell(person, other, call: call, starts: false);
    }
  }

  void _tell(_Person to, _Person about, {required String call, required bool starts}) {
    _write('${to.callId}/people/${about.uid}', {
      'name': about.name,
      'call': call,
      'starts': starts,
    });
  }

  /// Someone hung up.
  void remove(String uid) {
    final person = _people.remove(uid);
    if (person == null) return;
    unawaited(person.close());
    for (final other in _people.values) {
      if (other.callId != null) _write('${other.callId}/people/$uid', null);
    }
    _changed();
  }

  // --- Everyone else's side ---

  /// Connects to the people the caller names, as they join.
  void join(String callId) {
    _write('$callId/group/$uid', true);
    _peopleSub = _ref('$callId/people').onValue.listen(
      (event) => _follow(callId, event.snapshot.value),
      onError: (Object e) => _log('people of $callId: $e'),
    );
  }

  void _follow(String callId, Object? value) {
    if (_closed) return;
    final named = {
      if (value is Map)
        for (final entry in value.entries)
          if (entry.value case {'name': final String name, 'call': final String call}
              when entry.key != uid && !blocked.contains(entry.key))
            entry.key as String: (name, call, entry.value['starts'] == true),
    };
    for (final person in _people.values.toList()) {
      if (named[person.uid]?.$2 == person.path) continue;
      _people.remove(person.uid);
      unawaited(person.close());
    }
    for (final MapEntry(key: other, value: (name, call, starts)) in named.entries) {
      if (_people.containsKey(other)) continue;
      final person = _people[other] = _Person(uid: other, name: name);
      _connect(person, path: call, relayCall: callId, starts: starts, creates: starts);
    }
    _changed();
  }

  // --- Both ---

  void _connect(
    _Person person, {
    required String path,
    required String relayCall,
    required bool starts,
    bool creates = false,
  }) {
    person.path = path;
    final link = person.link = CallLink(
      rtdb: rtdb,
      path: 'calls/$path',
      uid: uid,
      peerUid: person.uid,
      starts: starts,
      creates: creates,
      microphone: microphone,
      camera: _camera,
      onChanged: _changed,
    );
    unawaited(link.open(getIceServers(relayCall)));
  }

  /// Shows this phone's camera to everyone, or stops.
  Future<void> setCamera(MediaStreamTrack? track) async {
    _camera = track;
    await Future.wait([
      for (final person in _people.values)
        if (person.link case final link?) link.setCamera(track),
    ]);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final people = _people.values.toList();
    _people.clear();
    await Future.wait([
      if (_peopleSub case final sub?) sub.cancel(),
      for (final person in people) person.close(),
    ]);
  }

  void _changed() {
    if (!_closed) onChanged(people);
  }

  void _write(String path, Object? value) {
    unawaited(_ref(path).set(value).catchError((Object e) => _log('write $path: $e')));
  }
}

class _Person {
  _Person({required this.uid, required this.name, this.callId});

  final String uid;
  final String name;

  /// Their own call, which only the caller knows.
  final String? callId;
  String? path;
  CallLink? link;
  bool joins = false;
  bool isOlderApp = false;
  StreamSubscription<DatabaseEvent>? groupSub;
  Timer? olderAppTimer;

  CallPerson get shown => CallPerson(
        uid: uid,
        name: name,
        state: isOlderApp && !joins && link?.state == CallPersonState.connected
            ? CallPersonState.olderApp
            : link?.state ?? CallPersonState.connecting,
        cameraOn: link?.peerCameraOn ?? false,
        stream: link?.stream,
      );

  Future<void> close() async {
    olderAppTimer?.cancel();
    await Future.wait([
      if (groupSub case final sub?) sub.cancel(),
      if (link case final link?) link.close(),
    ]);
  }
}

/// One phone's connection to one other phone, using a microphone and camera
/// that it does not own.
class CallLink {
  CallLink({
    required this.rtdb,
    required this.path,
    required this.uid,
    required this.peerUid,
    required this.starts,
    required this.creates,
    required this.microphone,
    required this.onChanged,
    MediaStreamTrack? camera,
  }) : _camera = camera;

  final FirebaseDatabase rtdb;
  final String path;
  final String uid;
  final String peerUid;
  final bool starts;

  /// Whether this side also has to name who may use [path].
  final bool creates;
  final MediaStream microphone;
  final VoidCallback onChanged;

  CallPersonState state = CallPersonState.connecting;
  bool peerCameraOn = false;
  MediaStream? stream;

  MediaStreamTrack? _camera;
  RTCPeerConnection? _pc;
  RTCRtpSender? _videoSender;
  final _subs = <StreamSubscription<DatabaseEvent>>[];
  final _seen = <String>{};
  final _waitingForDescription = <RTCIceCandidate>[];
  final _waitingToSend = <Map<String, Object?>>[];
  bool _described = false;
  bool _maySend = false;
  bool _closed = false;
  Timer? _giveUp;

  Future<void> open(Future<List<Map<String, dynamic>>> iceServers) async {
    _giveUp = Timer(signalingTimeouts.connect, () {
      if (state == CallPersonState.connecting) _setState(CallPersonState.failed);
    });
    try {
      final pc = await createPeerConnection({
        'iceServers': await iceServers,
        'sdpSemantics': 'unified-plan',
        'iceCandidatePoolSize': 2,
      });
      if (_closed) return await pc.close();
      _pc = pc;
      _listenTo(pc);
      for (final track in microphone.getAudioTracks()) {
        await pc.addTrack(track, microphone);
      }
      final camera = _camera;
      if (camera != null) {
        _videoSender = await pc.addTrack(camera, microphone);
      } else if (starts) {
        final transceiver = await pc.addTransceiver(
          kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
          init: RTCRtpTransceiverInit(
            direction: TransceiverDirection.SendRecv,
            streams: [microphone],
          ),
        );
        _videoSender = transceiver.sender;
      }
      if (_closed) return;
      if (starts) {
        if (creates) {
          await rtdb.ref('$path/participants').set({uid: true, peerUid: true});
        }
        _watch('answer', _onDescription);
        final offer = await pc.createOffer();
        await pc.setLocalDescription(offer);
        await _send('offer', offer);
      } else {
        _watch('offer', _onDescription);
      }
      _watch('candidates/$peerUid', _onCandidates);
      _watch('camera/$peerUid', (value) {
        if (value is! bool) return;
        peerCameraOn = value;
        onChanged();
      });
    } catch (e) {
      if (_closed) return;
      _log('$peerUid: $e');
      _setState(CallPersonState.failed);
    }
  }

  void _listenTo(RTCPeerConnection pc) {
    pc.onIceCandidate = (candidate) {
      if (_closed || (candidate.candidate ?? '').isEmpty) return;
      final payload = {
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      };
      _maySend ? _sendCandidate(payload) : _waitingToSend.add(payload);
    };
    pc.onTrack = (event) {
      if (_closed || event.streams.isEmpty) return;
      stream = event.streams.first;
      onChanged();
    };
    pc.onIceConnectionState = (ice) {
      switch (ice) {
        case RTCIceConnectionState.RTCIceConnectionStateConnected:
        case RTCIceConnectionState.RTCIceConnectionStateCompleted:
          _setState(CallPersonState.connected);
        case RTCIceConnectionState.RTCIceConnectionStateFailed:
          _setState(CallPersonState.failed);
        default:
      }
    };
  }

  void _setState(CallPersonState next) {
    if (_closed || state == next) return;
    state = next;
    if (next == CallPersonState.connected) {
      _giveUp?.cancel();
      unawaited(_limitVideo());
    }
    onChanged();
  }

  Future<void> _limitVideo() async {
    try {
      final parameters = _videoSender?.parameters;
      if (parameters?.encodings?.isEmpty ?? true) return;
      for (final encoding in parameters!.encodings!) {
        encoding.maxBitrate = _videoBitsPerSecond;
      }
      await _videoSender!.setParameters(parameters);
    } catch (e) {
      _log('video limit: $e');
    }
  }

  void _watch(String what, FutureOr<void> Function(Object? value) use) {
    if (_closed) return;
    _subs.add(rtdb.ref('$path/$what').onValue.listen(
      (event) async {
        if (_closed || event.snapshot.value == null) return;
        try {
          await use(event.snapshot.value);
        } catch (e) {
          if (!_closed) _log('$what of $peerUid: $e');
        }
      },
      onError: (Object e) => _log('listen to $what of $peerUid: $e'),
    ));
  }

  Future<void> _onDescription(Object? value) async {
    final pc = _pc;
    final data = decodeCallSignalPayload(value);
    if (pc == null || data == null || _described) return;
    _described = true;
    await pc.setRemoteDescription(
      RTCSessionDescription(data['sdp'] as String?, data['type'] as String?),
    );
    if (!starts) {
      await _acceptVideoLine(pc);
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      await _send('answer', answer);
    }
    final waiting = _waitingForDescription.toList();
    _waitingForDescription.clear();
    _canAddCandidates = true;
    for (final candidate in waiting) {
      await pc.addCandidate(candidate);
    }
  }

  bool _canAddCandidates = false;

  /// Answers with room for this phone's camera, on or off.
  Future<void> _acceptVideoLine(RTCPeerConnection pc) async {
    if (_videoSender != null) return;
    for (final transceiver in await pc.getTransceivers()) {
      if (transceiver.receiver.track?.kind != 'video') continue;
      await transceiver.setDirection(TransceiverDirection.SendRecv);
      await transceiver.sender.setStreams([microphone]);
      _videoSender = transceiver.sender;
      // The camera may have come on while this was being set up.
      if (_camera != null) await _videoSender!.replaceTrack(_camera);
      return;
    }
  }

  Future<void> _onCandidates(Object? value) async {
    if (value is! Map) return;
    for (final entry in value.entries) {
      if (!_seen.add('${entry.key}')) continue;
      final data = decodeCallSignalPayload(entry.value);
      final ice = data == null ? null : iceCandidateFromSignal(data);
      if (ice == null) continue;
      final candidate = RTCIceCandidate(ice.candidate, ice.sdpMid, ice.sdpMLineIndex);
      if (_canAddCandidates) {
        await _pc?.addCandidate(candidate);
      } else {
        _waitingForDescription.add(candidate);
      }
    }
  }

  Future<void> _send(String what, RTCSessionDescription description) async {
    await rtdb
        .ref('$path/$what')
        .set(jsonEncode({'type': description.type, 'sdp': description.sdp}));
    _maySend = true;
    _waitingToSend
      ..forEach(_sendCandidate)
      ..clear();
    _announceCamera();
  }

  void _sendCandidate(Map<String, Object?> payload) {
    unawaited(rtdb
        .ref('$path/candidates/$uid')
        .push()
        .set(jsonEncode(payload))
        .catchError((Object e) => _log('send candidate: $e')));
  }

  void _announceCamera() {
    unawaited(rtdb
        .ref('$path/camera/$uid')
        .set(_camera != null)
        .catchError((Object e) => _log('announce camera: $e')));
  }

  Future<void> setCamera(MediaStreamTrack? track) async {
    _camera = track;
    try {
      await _videoSender?.replaceTrack(track);
      if (!_closed && _maySend) _announceCamera();
    } catch (e) {
      _log('camera to $peerUid: $e');
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _giveUp?.cancel();
    final pc = _pc;
    _pc = null;
    await Future.wait([
      for (final sub in _subs) _quietly(sub.cancel),
      if (pc != null) _quietly(pc.close),
    ]);
    // The two phones made this place for themselves, so clear it away.
    // Not waited for: without a network it never finishes.
    unawaited(_quietly(rtdb.ref(path).remove));
  }

  Future<void> _quietly(Future<void> Function() action) async {
    try {
      await action().timeout(const Duration(seconds: 3));
    } catch (e) {
      _log('closing $peerUid: $e');
    }
  }
}

void _log(String message) => debugPrint('[GroupCall] $message');
