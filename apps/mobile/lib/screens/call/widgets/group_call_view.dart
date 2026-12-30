import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../services/group_call.dart';
import '../../chat/widgets/chat_avatar.dart';

/// What to show for someone on a family call, next to their name.
String callPersonLabel(CallPersonState state) => switch (state) {
      CallPersonState.connecting => l10n.connecting,
      CallPersonState.connected => l10n.connected,
      CallPersonState.failed => l10n.cantConnect,
      CallPersonState.olderApp => l10n.hearsOnlyYou,
    };

/// One person on a family call, on one line: their name and number, whether
/// they are connected, and a button to end their call or call them.
class CallPersonRow extends StatelessWidget {
  const CallPersonRow({
    super.key,
    required this.name,
    required this.status,
    this.phone,
    this.photoUrl,
    this.isConnected = false,
    this.isOnCall = false,
    this.onCall,
    this.onEnd,
  });

  final String name;
  final String status;
  final String? phone;
  final String? photoUrl;
  final bool isConnected;

  /// Their phone rings, or they are on the call.
  final bool isOnCall;
  final VoidCallback? onCall;
  final VoidCallback? onEnd;

  @override
  Widget build(BuildContext context) {
    final number = phone?.trim() ?? '';
    final onPressed = isOnCall ? onEnd : onCall;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isOnCall ? Colors.white24 : Colors.white10,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          ChatAvatar(name: name, photoUrl: photoUrl, radius: 20, onDark: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (number.isNotEmpty)
                  Text(
                    number,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 14),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 104),
            child: Text(
              status,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: isConnected ? const Color(0xFF7BE0A5) : Colors.white70,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onCall != null || onEnd != null) ...[
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: isOnCall ? l10n.endCallWith(name) : l10n.callName(name),
              onPressed: onPressed,
              icon: Icon(isOnCall ? Icons.call_end : Icons.call),
              style: IconButton.styleFrom(
                fixedSize: const Size(48, 48),
                foregroundColor: Colors.white,
                backgroundColor: isOnCall ? AppColors.danger : const Color(0xFF2E9E5B),
                disabledBackgroundColor: Colors.white10,
                disabledForegroundColor: Colors.white38,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The cameras that are on, side by side.
class GroupVideos extends StatelessWidget {
  const GroupVideos({super.key, required this.people, this.others = const []});

  final List<CallPerson> people;

  /// Pictures that come from somewhere else, such as this phone's camera.
  final List<Widget> others;

  static bool hasVideo(List<CallPerson> people) =>
      people.any((p) => p.cameraOn && p.stream != null);

  @override
  Widget build(BuildContext context) {
    final tiles = [
      ...others,
      for (final person in people)
        if (person.stream != null && person.cameraOn) _VideoOf(person, key: ValueKey(person.uid)),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        // A browser plays sound only through a video view; phones do it alone.
        if (kIsWeb)
          for (final person in people)
            if (person.stream != null && !person.cameraOn)
              Offstage(child: _VideoOf(person, key: ValueKey('sound-${person.uid}'))),
        LayoutBuilder(builder: (_, box) {
          final columns = tiles.length < 2 || (tiles.length == 2 && box.maxWidth < box.maxHeight)
              ? 1
              : 2;
          final rows = [
            for (var i = 0; i < tiles.length; i += columns)
              tiles.sublist(i, i + columns > tiles.length ? tiles.length : i + columns),
          ];
          return Column(children: [
            for (final row in rows)
              Expanded(
                child: Row(children: [
                  for (final tile in row)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: ColoredBox(
                            color: Colors.black26,
                            child: SizedBox.expand(child: tile),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
          ]);
        }),
      ],
    );
  }
}

/// A picture with a name in its corner.
class NamedVideo extends StatelessWidget {
  const NamedVideo({
    super.key,
    required this.name,
    required this.renderer,
    this.mirror = false,
  });

  final String name;
  final RTCVideoRenderer renderer;
  final bool mirror;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RTCVideoView(
          renderer,
          mirror: mirror,
          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        ),
        Positioned(
          left: 8,
          bottom: 8,
          right: 8,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _VideoOf extends StatefulWidget {
  const _VideoOf(this.person, {super.key});

  final CallPerson person;

  @override
  State<_VideoOf> createState() => _VideoOfState();
}

class _VideoOfState extends State<_VideoOf> {
  final _renderer = RTCVideoRenderer();
  Future<void>? _ready;

  @override
  void initState() {
    super.initState();
    _ready = _renderer.initialize();
    unawaited(_attach());
  }

  @override
  void didUpdateWidget(_VideoOf old) {
    super.didUpdateWidget(old);
    if (!identical(old.person.stream, widget.person.stream)) unawaited(_attach());
  }

  Future<void> _attach() async {
    try {
      await _ready;
      final stream = widget.person.stream;
      if (!mounted || stream == null) return;
      final pictures = stream.getVideoTracks();
      await _renderer.setSrcObject(
        stream: stream,
        trackId: pictures.isEmpty ? null : pictures.first.id,
      );
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('[GroupCall] show ${widget.person.uid}: $e');
    }
  }

  @override
  void dispose() {
    // Disposing one that is still starting would leave it behind.
    unawaited(_ready?.whenComplete(_renderer.dispose).catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NamedVideo(name: widget.person.name, renderer: _renderer);
}
