import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../models/family_member_model.dart';
import '../../providers/call_provider.dart';
import '../../services/call_permissions.dart';
import '../../services/group_call.dart';
import '../../services/ringback_player.dart';
import '../../services/webrtc_service.dart';
import 'widgets/call_button.dart';
import 'widgets/call_controls_panel.dart';
import 'widgets/group_call_view.dart';

/// A family call, for the person who started it: one line for each person, and
/// everyone who answers joins the same conversation.
class CallQueueScreen extends ConsumerStatefulWidget {
  const CallQueueScreen({super.key});

  @override
  ConsumerState<CallQueueScreen> createState() => _CallQueueScreenState();
}

class _CallQueueScreenState extends ConsumerState<CallQueueScreen> {
  late final CallQueueNotifier _queue = ref.read(callQueueProvider.notifier);
  late final RingbackPlayer _ringback = ref.read(ringbackPlayerProvider);
  late final WebRtcService _webrtc = ref.read(webRtcServiceProvider);
  final _selfRenderer = RTCVideoRenderer();
  bool _selfReady = false;
  bool _speaker = true;
  bool _frontCamera = true;
  Timer? _clock;
  int _elapsed = 0;

  @override
  void initState() {
    super.initState();
    _webrtc.people.addListener(_refresh);
    _webrtc.video.addListener(_refresh);
    unawaited(_selfRenderer.initialize().then((_) {
      _selfReady = true;
      _refresh();
    }, onError: (Object e) => debugPrint('[FamilyCall] self view: $e')));
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ref.read(callQueueProvider).onCallCount > 0) {
        setState(() => _elapsed++);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncRingback(ref.read(callQueueProvider));
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _webrtc.people.removeListener(_refresh);
    _webrtc.video.removeListener(_refresh);
    unawaited(_ringback.setPlaying(false));
    unawaited(_selfRenderer.dispose().catchError((_) {}));
    // Leaving with the back button must not leave the family's phones ringing.
    Future.microtask(_queue.endFamilyCall);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    final camera = _webrtc.cameraStream;
    if (_selfReady && !identical(_selfRenderer.srcObject, camera)) {
      _selfRenderer.srcObject = camera;
    }
    setState(() {});
  }

  /// The caller hears ringing until someone answers. After that it would get in
  /// the way of the conversation.
  void _syncRingback(CallQueueState queue) {
    unawaited(_ringback.setPlaying(queue.isActive && queue.answeredCount == 0));
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleVideo(CallQueueState queue) async {
    final turnOn = !_webrtc.video.value.cameraOn;
    if (turnOn && queue.onCallCount + 1 > maxOnVideoCall) {
      return _say(l10n.videoWorksForUpTo(maxOnVideoCall));
    }
    if (turnOn && !await requestCallMediaPermissions(video: true)) {
      if (mounted) await showCallPermissionDeniedDialog(context, cameraOnly: true);
      return;
    }
    try {
      await _webrtc.setCameraOn(turnOn);
      if (turnOn) _frontCamera = true;
      _refresh();
    } catch (e) {
      debugPrint('[FamilyCall] camera: $e');
      if (mounted) _say(l10n.yourCameraDidntStartYouCan);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(callQueueProvider, (_, next) => _syncRingback(next));
    final queue = ref.watch(callQueueProvider);

    if (queue.isComplete) {
      return _SummaryScreen(
        answered: queue.answeredCount,
        error: queue.error,
        onDone: () {
          _queue.reset();
          context.pop();
        },
      );
    }

    final people = _webrtc.people.value;
    final video = _webrtc.video.value;
    final onCall = queue.onCallCount > 0;
    final ringing = queue.ringingMember;
    final cameraOn = onCall && video.cameraOn && _webrtc.cameraStream != null;
    final showVideos = cameraOn || GroupVideos.hasVideo(people);
    final hasMore = ringing != null || (queue.nextWaiting != null && !queue.isFull);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _queue.endFamilyCall();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF101A28),
        body: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 16),
              Text(
                l10n.familyCall,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                onCall
                    ? formatDuration(_elapsed)
                    : ringing == null
                        ? l10n.connecting
                        : l10n.sPhoneIsBeingCalled(ringing.displayName),
                key: const Key('family-call-title'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 18),
              ),
              const SizedBox(height: 12),
              // Kept in place without pictures: in a browser it plays the sound.
              Expanded(
                flex: showVideos ? 3 : 0,
                child: SizedBox(
                  height: showVideos ? null : 0,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    child: GroupVideos(
                      people: people,
                      others: [
                        if (cameraOn)
                          NamedVideo(
                            name: l10n.you,
                            renderer: _selfRenderer,
                            mirror: _frontCamera,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final member in queue.members) _row(queue, member, people),
                    if (queue.isFull)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          l10n.callIsFull(queue.limit),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 15),
                        ),
                      ),
                  ],
                ),
              ),
              if (onCall && hasMore)
                TextButton(
                  onPressed: _queue.stopCalling,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 48),
                  ),
                  child: Text(l10n.stopCalling),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: onCall
                    ? ValueListenableBuilder(
                        valueListenable: _webrtc.muted,
                        builder: (_, muted, __) => CallControlsPanel(
                          speakerOn: _speaker,
                          cameraOn: video.cameraOn,
                          muted: muted,
                          video: video.canSwitch
                              ? VideoControl.ready
                              : VideoControl.notYet,
                          onSpeaker: () {
                            setState(() => _speaker = !_speaker);
                            unawaited(_webrtc.setSpeakerphone(_speaker));
                          },
                          onVideo: () => unawaited(_toggleVideo(queue)),
                          onMute: () => _webrtc.toggleMute(!muted),
                          onFlip: () async {
                            if (await _webrtc.switchCamera() && mounted) {
                              setState(() => _frontCamera = !_frontCamera);
                            }
                          },
                          onEnd: _queue.endFamilyCall,
                        ),
                      )
                    : CallButton(
                        icon: Icons.call_end,
                        label: l10n.stopCalling,
                        size: 64,
                        color: AppColors.danger,
                        onTap: _queue.endFamilyCall,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(CallQueueState queue, FamilyMemberModel member, List<CallPerson> people) {
    final status = queue.statuses[member.uid] ?? CallQueueMemberStatus.waiting;
    final person = people.where((p) => p.uid == member.uid).firstOrNull;
    final link = person?.state ?? CallPersonState.connecting;
    final isOnCall = status == CallQueueMemberStatus.calling ||
        status == CallQueueMemberStatus.answered;
    return CallPersonRow(
      key: ValueKey(member.uid),
      name: member.displayName,
      phone: member.phone,
      photoUrl: member.photoURL,
      isOnCall: isOnCall,
      isConnected: status == CallQueueMemberStatus.answered &&
          link == CallPersonState.connected,
      status: switch (status) {
        CallQueueMemberStatus.waiting => l10n.waiting,
        CallQueueMemberStatus.calling => l10n.ringing,
        CallQueueMemberStatus.answered => callPersonLabel(link),
        CallQueueMemberStatus.left => l10n.leftTheCall,
        CallQueueMemberStatus.failed => l10n.cantConnect,
        CallQueueMemberStatus.skipped => l10n.skipped,
        CallQueueMemberStatus.noAnswer => l10n.noAnswer,
        CallQueueMemberStatus.coming => l10n.coming,
        CallQueueMemberStatus.later => l10n.later,
      },
      onCall: queue.isFull ? null : () => unawaited(_queue.callNow(member)),
      onEnd: () => unawaited(_queue.endPerson(member)),
    );
  }
}

class _SummaryScreen extends StatelessWidget {
  const _SummaryScreen({
    required this.answered,
    required this.onDone,
    this.error,
  });

  final int answered;
  final String? error;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n.finishedCalling)),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              answered > 0 ? Icons.check_circle : Icons.phone_missed,
              color: answered > 0 ? AppColors.success : AppColors.textSecondary,
              size: 64,
            ),
            const SizedBox(height: 16),
            Text(
              error ?? switch (answered) {
                0 => l10n.noOneAnsweredThisTime,
                1 => l10n.n1PersonAnswered,
                _ => l10n.peopleAnswered(answered),
              },
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            if (answered == 0) ...[
              const SizedBox(height: 8),
              Text(
                l10n.youCanSendAMessageAnd,
                textAlign: TextAlign.center,
              ),
            ],
            const Spacer(),
            ElevatedButton(onPressed: onDone, child: Text(l10n.done)),
          ],
        ),
      ),
    );
  }
}
