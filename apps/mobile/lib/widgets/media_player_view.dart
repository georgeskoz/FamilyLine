import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Plays a shared video or voice clip, with a scrubber and tap to pause.
class MediaPlayerView extends StatefulWidget {
  const MediaPlayerView({super.key, required this.url, this.audioOnly = false});

  final String url;
  final bool audioOnly;

  @override
  State<MediaPlayerView> createState() => _MediaPlayerViewState();
}

class _MediaPlayerViewState extends State<MediaPlayerView> {
  late final VideoPlayerController _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller.addListener(_refresh);
    _start();
  }

  Future<void> _start() async {
    try {
      await _controller.initialize();
      if (mounted) await _controller.play();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_refresh);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggle() =>
      _controller.value.isPlaying ? _controller.pause() : _controller.play();

  @override
  Widget build(BuildContext context) {
    final value = _controller.value;
    if (_failed || value.hasError) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'This clip cannot be played on this phone. Try opening it on the '
            'FamilyLine website.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
    }
    if (!value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: GestureDetector(
            onTap: _toggle,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.audioOnly)
                  const SizedBox(width: double.infinity, height: 160)
                else
                  AspectRatio(
                    aspectRatio: value.aspectRatio,
                    child: VideoPlayer(_controller),
                  ),
                if (widget.audioOnly || !value.isPlaying)
                  IconButton(
                    tooltip: value.isPlaying ? 'Pause' : 'Play',
                    onPressed: _toggle,
                    iconSize: 72,
                    color: Colors.white70,
                    icon: Icon(
                      value.isPlaying
                          ? Icons.pause_circle_filled
                          : Icons.play_circle_fill,
                    ),
                  ),
              ],
            ),
          ),
        ),
        VideoProgressIndicator(
          _controller,
          allowScrubbing: true,
          padding: const EdgeInsets.all(12),
        ),
      ],
    );
  }
}
