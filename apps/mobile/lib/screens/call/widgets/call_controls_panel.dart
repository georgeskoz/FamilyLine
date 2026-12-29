import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import 'call_button.dart';

enum VideoControl {
  /// Still ringing or connecting.
  notYet,

  /// The other person's app can't show a camera turned on mid-call.
  unsupported,
  ready,
}

/// The buttons at the bottom of a call. End never moves, so people can find it
/// without looking.
class CallControlsPanel extends StatelessWidget {
  const CallControlsPanel({
    super.key,
    required this.speakerOn,
    required this.cameraOn,
    required this.muted,
    required this.video,
    required this.onSpeaker,
    required this.onVideo,
    required this.onMute,
    required this.onFlip,
    required this.onEnd,
  });

  final bool speakerOn;
  final bool cameraOn;
  final bool muted;
  final VideoControl video;
  final VoidCallback onSpeaker;
  final VoidCallback onVideo;
  final VoidCallback onMute;
  final VoidCallback onFlip;
  final VoidCallback onEnd;

  static const _size = 64.0;

  @override
  Widget build(BuildContext context) {
    Widget row(List<Widget?> buttons) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final button in buttons)
              Expanded(child: Center(child: button)),
          ],
        );

    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
      decoration: BoxDecoration(
        color: const Color(0xE61C2430),
        borderRadius: BorderRadius.circular(32),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row([
            CallButton(
              icon: speakerOn ? Icons.volume_up : Icons.volume_off,
              label: l10n.speaker,
              size: _size,
              isOn: speakerOn,
              onTap: onSpeaker,
            ),
            CallButton(
              icon: cameraOn ? Icons.videocam : Icons.videocam_off,
              label: l10n.video,
              size: _size,
              isOn: cameraOn,
              dimmed: video == VideoControl.unsupported,
              onTap: video == VideoControl.notYet ? null : onVideo,
            ),
            CallButton(
              icon: muted ? Icons.mic_off : Icons.mic,
              label: l10n.mute,
              size: _size,
              isOn: muted,
              onTap: onMute,
            ),
          ]),
          const SizedBox(height: 16),
          row([
            if (cameraOn)
              CallButton(
                icon: Icons.cameraswitch,
                label: l10n.flip,
                size: _size,
                onTap: onFlip,
              )
            else
              null,
            CallButton(
              icon: Icons.call_end,
              label: l10n.end,
              size: _size,
              color: AppColors.danger,
              onTap: onEnd,
            ),
            null,
          ]),
        ],
      ),
    );
  }
}
