import 'package:familyline/services/media_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

const _sdp = 'v=0\r\n'
    'a=group:BUNDLE 0 1\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
    'a=mid:0\r\n'
    'a=sendrecv\r\n'
    'a=ssrc:1 cname:x\r\n'
    'm=video 9 UDP/TLS/RTP/SAVPF 96\r\n'
    'a=mid:1\r\n'
    'a=recvonly\r\n';

typedef Report = ({String id, String type, Map<dynamic, dynamic> values});

Report r(String id, String type, Map<dynamic, dynamic> values) =>
    (id: id, type: type, values: values);

void main() {
  group('parseSdpMediaSections', () {
    test('reads kind, mid and direction for each m-line', () {
      final sections = parseSdpMediaSections(_sdp);
      expect(sections.map((s) => s.kind), ['audio', 'video']);
      expect(sections[0].direction, 'sendrecv');
      expect(sections[0].hasSsrc, isTrue);
      expect(sections[1].direction, 'recvonly');
      expect(sections[1].mid, '1');
      expect(sections[1].sends, isFalse);
      expect(sections[1].receives, isTrue);
    });

    test('defaults to sendrecv and flags rejected sections', () {
      final sections = parseSdpMediaSections(
        'm=video 0 UDP/TLS/RTP/SAVPF 96\nm=audio 9 UDP/TLS/RTP/SAVPF 111\n',
      );
      expect(sections[0].rejected, isTrue);
      expect(sections[0].sends, isFalse);
      expect(sections[1].direction, 'sendrecv');
    });

    test('summarizeSdp is readable and tolerates empty input', () {
      expect(summarizeSdp(_sdp), 'audio(sendrecv mid=0) video(recvonly mid=1)');
      expect(summarizeSdp(null), 'none');
      expect(summarizeSdp(''), 'none');
    });
  });

  group('parseMediaFlow', () {
    test('handles the string-typed numbers iOS reports', () {
      final flow = parseMediaFlow([
        r('ob-v', 'outbound-rtp', {
          'kind': 'video',
          'bytesSent': '5000',
          'framesEncoded': '40',
          'frameWidth': '640',
        }),
        r('ob-a', 'outbound-rtp', {'kind': 'audio', 'bytesSent': 900}),
        r('ib-v', 'inbound-rtp', {
          'kind': 'video',
          'bytesReceived': '0',
          'framesDecoded': '0',
        }),
        r('ib-a', 'inbound-rtp', {'mediaType': 'audio', 'bytesReceived': 700}),
        r('T01', 'transport', {'selectedCandidatePairId': 'CP1'}),
        r('CP1', 'candidate-pair', {
          'state': 'succeeded',
          'localCandidateId': 'L1',
          'remoteCandidateId': 'R1',
        }),
        r('L1', 'local-candidate', {'candidateType': 'srflx'}),
        r('R1', 'remote-candidate', {'candidateType': 'host'}),
      ]);
      expect(flow.videoBytesSent, 5000);
      expect(flow.videoFramesEncoded, 40);
      expect(flow.localVideoWidth, 640);
      expect(flow.videoBytesReceived, 0);
      expect(flow.audioBytesSent, 900);
      expect(flow.audioBytesReceived, 700);
      expect(flow.hasVideoSender, isTrue);
      expect(flow.hasVideoReceiver, isTrue);
      expect(flow.pathLabel, 'srflx <-> host');
    });

    test('falls back to the nominated succeeded pair without a transport', () {
      final flow = parseMediaFlow([
        r('CP9', 'candidate-pair', {
          'state': 'succeeded',
          'nominated': true,
          'localCandidateId': 'L',
          'remoteCandidateId': 'R',
        }),
        r('L', 'local-candidate', {'candidateType': 'relay'}),
        r('R', 'remote-candidate', {'candidateType': 'relay'}),
      ]);
      expect(flow.hasSelectedPair, isTrue);
      expect(flow.pathLabel, 'relay <-> relay');
    });

    test('empty stats mean no network path', () {
      final flow = parseMediaFlow(const []);
      expect(flow.hasSelectedPair, isFalse);
      expect(flow.pathLabel, contains('no working network path'));
    });
  });

  group('diagnoseMediaFlow', () {
    MediaVerdict verdict(
      MediaFlowSnapshot flow, {
      bool ice = true,
      bool video = true,
      bool trackSeen = true,
      bool rendered = false,
      int secs = 10,
    }) {
      return diagnoseMediaFlow(
        flow: flow,
        iceConnected: ice,
        expectVideo: video,
        remoteVideoTrackSeen: trackSeen,
        remoteFrameRendered: rendered,
        secondsSinceConnected: secs,
      );
    }

    test('a camera that is off on purpose is not a problem', () {
      final v = diagnoseMediaFlow(
        flow: MediaFlowSnapshot.empty,
        iceConnected: true,
        expectVideo: true,
        expectOutgoing: false,
        expectIncoming: false,
        remoteVideoTrackSeen: true,
        remoteFrameRendered: false,
        secondsSinceConnected: 10,
      );
      expect(v.isProblem, isFalse);
    });

    test('ICE not connected is a network path problem, not a video bug', () {
      final v = verdict(MediaFlowSnapshot.empty, ice: false);
      expect(v.problem, MediaProblem.noNetworkPath);
      expect(v.isProblem, isTrue);
    });

    test('voice calls never report a video problem', () {
      expect(verdict(MediaFlowSnapshot.empty, video: false).isProblem, isFalse);
    });

    test('gives video a few seconds before complaining', () {
      expect(verdict(MediaFlowSnapshot.empty, secs: 1).problem,
          MediaProblem.waiting);
    });

    test('no outbound video bytes means this phone is not sending', () {
      final v = verdict(const MediaFlowSnapshot(audioBytesSent: 10));
      expect(v.problem, MediaProblem.notSendingVideo);
    });

    test('audio arriving without video means the peer is not sending video',
        () {
      final v = verdict(const MediaFlowSnapshot(
        videoBytesSent: 100,
        audioBytesReceived: 50,
      ));
      expect(v.problem, MediaProblem.peerNotSendingVideo);
    });

    test('nothing arriving at all points at the network path', () {
      final v = verdict(const MediaFlowSnapshot(videoBytesSent: 100));
      expect(v.problem, MediaProblem.onlyAudioFlowing);
    });

    test('packets without decoded frames is a decoder problem', () {
      final v = verdict(const MediaFlowSnapshot(
        videoBytesSent: 100,
        videoBytesReceived: 100,
      ));
      expect(v.problem, MediaProblem.decoderStalled);
    });

    test('decoded frames that never render are a renderer wiring problem', () {
      final v = verdict(const MediaFlowSnapshot(
        videoBytesSent: 100,
        videoBytesReceived: 100,
        videoFramesDecoded: 30,
      ));
      expect(v.problem, MediaProblem.rendererNotAttached);
      expect(v.message, contains('Re-attaching'));
    });

    test('decoded frames with no remote track event blames the track event',
        () {
      final v = verdict(
        const MediaFlowSnapshot(
          videoBytesSent: 100,
          videoBytesReceived: 100,
          videoFramesDecoded: 30,
        ),
        trackSeen: false,
      );
      expect(v.problem, MediaProblem.peerNotSendingVideo);
      expect(v.message, contains('never received the remote video track'));
    });

    test('everything flowing and rendered is healthy', () {
      final v = verdict(
        const MediaFlowSnapshot(
          videoBytesSent: 100,
          videoBytesReceived: 100,
          videoFramesDecoded: 30,
        ),
        rendered: true,
      );
      expect(v.problem, MediaProblem.none);
      expect(v.isProblem, isFalse);
    });
  });
}
