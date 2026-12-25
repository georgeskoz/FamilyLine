// Pure helpers that explain why a connected call shows no video: SDP
// m-line summaries, WebRTC stats parsing, and a plain-language verdict.
// Kept free of plugin imports so it can be unit tested without a device.

class SdpMediaSection {
  const SdpMediaSection({
    required this.kind,
    required this.direction,
    required this.rejected,
    this.mid,
    this.hasSsrc = false,
  });

  final String kind;
  final String direction;
  final bool rejected;
  final String? mid;
  final bool hasSsrc;

  /// True when the section tells the remote side we will send this media.
  bool get sends =>
      !rejected && (direction == 'sendrecv' || direction == 'sendonly');

  /// True when the section says we are willing to receive this media.
  bool get receives =>
      !rejected && (direction == 'sendrecv' || direction == 'recvonly');

  @override
  String toString() =>
      '$kind(${rejected ? 'rejected' : direction}${mid == null ? '' : ' mid=$mid'})';
}

/// One entry per `m=` line with the effective `a=sendrecv|sendonly|recvonly|
/// inactive` direction (defaults to sendrecv, as in the SDP spec).
List<SdpMediaSection> parseSdpMediaSections(String? sdp) {
  if (sdp == null || sdp.isEmpty) return const [];
  final sections = <SdpMediaSection>[];
  String? kind;
  var port = 9;
  var direction = 'sendrecv';
  String? mid;
  var hasSsrc = false;

  void flush() {
    final current = kind;
    if (current == null) return;
    sections.add(SdpMediaSection(
      kind: current,
      direction: direction,
      rejected: port == 0,
      mid: mid,
      hasSsrc: hasSsrc,
    ));
  }

  for (final raw in sdp.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.startsWith('m=')) {
      flush();
      final parts = line.substring(2).split(' ');
      kind = parts.first;
      port = parts.length > 1 ? int.tryParse(parts[1]) ?? 9 : 9;
      direction = 'sendrecv';
      mid = null;
      hasSsrc = false;
    } else if (kind != null) {
      if (line == 'a=sendrecv' ||
          line == 'a=sendonly' ||
          line == 'a=recvonly' ||
          line == 'a=inactive') {
        direction = line.substring(2);
      } else if (line.startsWith('a=mid:')) {
        mid = line.substring(6);
      } else if (line.startsWith('a=ssrc:')) {
        hasSsrc = true;
      }
    }
  }
  flush();
  return sections;
}

String summarizeSdp(String? sdp) {
  final sections = parseSdpMediaSections(sdp);
  if (sections.isEmpty) return 'none';
  return sections.join(' ');
}

/// What the stats of one call looked like at one moment.
class MediaFlowSnapshot {
  const MediaFlowSnapshot({
    this.audioBytesSent = 0,
    this.audioBytesReceived = 0,
    this.videoBytesSent = 0,
    this.videoBytesReceived = 0,
    this.videoFramesEncoded = 0,
    this.videoFramesDecoded = 0,
    this.videoPacketsLost = 0,
    this.remoteVideoWidth = 0,
    this.localVideoWidth = 0,
    this.hasVideoSender = false,
    this.hasVideoReceiver = false,
    this.selectedPairState,
    this.localCandidateType,
    this.remoteCandidateType,
    this.qualityLimitation,
  });

  static const empty = MediaFlowSnapshot();

  final int audioBytesSent;
  final int audioBytesReceived;
  final int videoBytesSent;
  final int videoBytesReceived;
  final int videoFramesEncoded;
  final int videoFramesDecoded;
  final int videoPacketsLost;
  final int remoteVideoWidth;
  final int localVideoWidth;
  final bool hasVideoSender;
  final bool hasVideoReceiver;
  final String? selectedPairState;
  final String? localCandidateType;
  final String? remoteCandidateType;
  final String? qualityLimitation;

  bool get hasSelectedPair => selectedPairState == 'succeeded';

  String get pathLabel {
    if (!hasSelectedPair) return 'no working network path yet';
    return '${localCandidateType ?? '?'} <-> ${remoteCandidateType ?? '?'}';
  }

  String get summary =>
      'path=$pathLabel | audio up=${audioBytesSent}B down=${audioBytesReceived}B'
      ' | video up=${videoBytesSent}B(enc=$videoFramesEncoded)'
      ' down=${videoBytesReceived}B(dec=$videoFramesDecoded)'
      '${videoPacketsLost > 0 ? ' lost=$videoPacketsLost' : ''}'
      '${qualityLimitation == null || qualityLimitation == 'none' ? '' : ' limit=$qualityLimitation'}';
}

int _asInt(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return num.tryParse(value)?.toInt() ?? 0;
  return 0;
}

String? _asString(Object? value) {
  if (value == null) return null;
  final text = value.toString();
  return text.isEmpty ? null : text;
}

String? _mediaKind(Map<dynamic, dynamic> values) {
  final kind = values['kind'] ?? values['mediaType'];
  return kind?.toString();
}

/// Reduce raw `getStats()` reports (`type` + `values`) to a snapshot.
///
/// iOS reports numbers as strings, so every number goes through [_asInt].
MediaFlowSnapshot parseMediaFlow(
  Iterable<({String id, String type, Map<dynamic, dynamic> values})> reports,
) {
  var audioUp = 0, audioDown = 0, videoUp = 0, videoDown = 0;
  var encoded = 0, decoded = 0, lost = 0, remoteWidth = 0, localWidth = 0;
  var hasSender = false, hasReceiver = false;
  String? limitation;
  String? selectedPairId;
  final pairs = <String, Map<dynamic, dynamic>>{};
  final candidates = <String, Map<dynamic, dynamic>>{};

  for (final report in reports) {
    final v = report.values;
    switch (report.type) {
      case 'outbound-rtp':
        final bytes = _asInt(v['bytesSent']);
        if (_mediaKind(v) == 'video') {
          hasSender = true;
          videoUp += bytes;
          encoded += _asInt(v['framesEncoded']);
          localWidth = _asInt(v['frameWidth']) > localWidth
              ? _asInt(v['frameWidth'])
              : localWidth;
          limitation = _asString(v['qualityLimitationReason']) ?? limitation;
        } else if (_mediaKind(v) == 'audio') {
          audioUp += bytes;
        }
      case 'inbound-rtp':
        final bytes = _asInt(v['bytesReceived']);
        if (_mediaKind(v) == 'video') {
          hasReceiver = true;
          videoDown += bytes;
          decoded += _asInt(v['framesDecoded']);
          lost += _asInt(v['packetsLost']);
          remoteWidth = _asInt(v['frameWidth']) > remoteWidth
              ? _asInt(v['frameWidth'])
              : remoteWidth;
        } else if (_mediaKind(v) == 'audio') {
          audioDown += bytes;
        }
      case 'transport':
        selectedPairId = _asString(v['selectedCandidatePairId']) ?? selectedPairId;
      case 'candidate-pair':
        pairs[report.id] = v;
      case 'local-candidate':
      case 'remote-candidate':
        candidates[report.id] = v;
    }
  }

  Map<dynamic, dynamic>? pair = selectedPairId == null ? null : pairs[selectedPairId];
  pair ??= pairs.values.cast<Map<dynamic, dynamic>?>().firstWhere(
        (p) =>
            p != null &&
            (p['nominated'] == true ||
                p['nominated']?.toString() == 'true' ||
                p['selected'] == true) &&
            p['state']?.toString() == 'succeeded',
        orElse: () => null,
      );

  return MediaFlowSnapshot(
    audioBytesSent: audioUp,
    audioBytesReceived: audioDown,
    videoBytesSent: videoUp,
    videoBytesReceived: videoDown,
    videoFramesEncoded: encoded,
    videoFramesDecoded: decoded,
    videoPacketsLost: lost,
    remoteVideoWidth: remoteWidth,
    localVideoWidth: localWidth,
    hasVideoSender: hasSender,
    hasVideoReceiver: hasReceiver,
    selectedPairState: _asString(pair?['state']),
    localCandidateType:
        _asString(candidates[_asString(pair?['localCandidateId'])]?['candidateType']),
    remoteCandidateType:
        _asString(candidates[_asString(pair?['remoteCandidateId'])]?['candidateType']),
    qualityLimitation: limitation,
  );
}

enum MediaProblem {
  none,
  waiting,
  noNetworkPath,
  notSendingVideo,
  peerNotSendingVideo,
  decoderStalled,
  rendererNotAttached,
  onlyAudioFlowing,
}

class MediaVerdict {
  const MediaVerdict(this.problem, this.message);

  final MediaProblem problem;
  final String message;

  /// What to tell the people on the call. [message] is for diagnostics.
  String get friendlyMessage => switch (problem) {
        MediaProblem.none => '',
        MediaProblem.waiting => 'Starting video…',
        MediaProblem.notSendingVideo =>
          'They can’t see you. Try turning your camera off and on.',
        MediaProblem.peerNotSendingVideo =>
          'You can hear them, but their camera isn’t coming through.',
        MediaProblem.noNetworkPath ||
        MediaProblem.onlyAudioFlowing ||
        MediaProblem.decoderStalled ||
        MediaProblem.rendererNotAttached =>
          'The connection is weak. Moving closer to Wi-Fi may help.',
      };

  bool get isProblem =>
      problem != MediaProblem.none && problem != MediaProblem.waiting;
}

/// Decide which stage of the video pipeline is broken, from the earliest
/// stage to the latest, using only this phone's view.
///
/// [remoteFrameRendered] is true once the native renderer reported a frame
/// (or a video size) for the remote renderer.
MediaVerdict diagnoseMediaFlow({
  required MediaFlowSnapshot flow,
  required bool iceConnected,
  required bool expectVideo,
  bool expectOutgoing = true,
  bool expectIncoming = true,
  required bool remoteVideoTrackSeen,
  required bool remoteFrameRendered,
  required int secondsSinceConnected,
}) {
  if (!iceConnected) {
    return const MediaVerdict(
      MediaProblem.noNetworkPath,
      'The two phones have not found a network path yet (ICE not connected). '
      'STUN-only calls fail between cellular/strict networks; a TURN relay is needed.',
    );
  }
  if (!expectVideo) {
    return const MediaVerdict(MediaProblem.none, 'Voice call.');
  }
  if (secondsSinceConnected < 4) {
    return const MediaVerdict(MediaProblem.waiting, 'Starting video…');
  }
  if (expectOutgoing && flow.videoBytesSent == 0) {
    return const MediaVerdict(
      MediaProblem.notSendingVideo,
      'This phone is not sending any video bytes. The camera track is '
      'missing, disabled, or not being encoded.',
    );
  }
  if (!expectIncoming) {
    return const MediaVerdict(MediaProblem.none, 'Their camera is off.');
  }
  if (flow.videoBytesReceived == 0) {
    if (flow.audioBytesReceived > 0) {
      return const MediaVerdict(
        MediaProblem.peerNotSendingVideo,
        'Audio arrives but no video packets do. The other phone is not '
        'sending video (check its diagnostics).',
      );
    }
    return const MediaVerdict(
      MediaProblem.onlyAudioFlowing,
      'Nothing is arriving from the other phone yet, audio or video. The '
      'network path is not carrying media.',
    );
  }
  if (flow.videoFramesDecoded == 0) {
    return const MediaVerdict(
      MediaProblem.decoderStalled,
      'Video packets arrive but no frames were decoded.',
    );
  }
  if (!remoteFrameRendered) {
    return MediaVerdict(
      remoteVideoTrackSeen
          ? MediaProblem.rendererNotAttached
          : MediaProblem.peerNotSendingVideo,
      remoteVideoTrackSeen
          ? 'Frames are decoded but the on-screen renderer has not shown one. '
              'Re-attaching the remote video.'
          : 'Frames are decoded but the app never received the remote video '
              'track event.',
    );
  }
  return const MediaVerdict(MediaProblem.none, 'Video is flowing both ways.');
}
