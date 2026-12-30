import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../core/constants.dart';
import '../../../core/friendly_errors.dart';
import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/chat_message_model.dart';
import '../../../widgets/media_source_sheet.dart';

typedef ChatSendText = Future<void> Function(String text, ChatReplyTo? replyTo);
typedef ChatSendMedia = Future<void> Function({
  required ChatMessageType type,
  required File file,
  required String extension,
  required String messageId,
  int duration,
  String? thumbnailUrl,
  ChatReplyTo? replyTo,
});

class ChatComposerBar extends StatefulWidget {
  const ChatComposerBar({
    super.key,
    required this.onSendText,
    required this.onSendMedia,
    this.replyTo,
    this.replyPreview,
    this.onCancelReply,
  });

  final ChatSendText onSendText;
  final ChatSendMedia onSendMedia;
  final ChatReplyTo? replyTo;
  final String? replyPreview;
  final VoidCallback? onCancelReply;

  @override
  State<ChatComposerBar> createState() => _ChatComposerBarState();
}

class _ChatComposerBarState extends State<ChatComposerBar> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _recorder = AudioRecorder();
  final _uuid = const Uuid();

  bool _sending = false;
  bool _recording = false;
  bool _recordedReady = false;
  double _recordElapsed = 0;
  Timer? _recordTimer;
  String? _recordedPath;
  List<double> _levels = const [];

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    _recorder.dispose();
    super.dispose();
  }

  int get _recordSeconds => _recordElapsed.floor();

  Future<void> _sendText() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.onSendText(text, widget.replyTo);
      _controller.clear();
      widget.onCancelReply?.call();
      _focusNode.requestFocus();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _startRecording() async {
    if (_recording || _sending) return;
    final allowed = await _recorder.hasPermission();
    if (!allowed) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
              l10n.turnOnMicrophoneForFamilylineIn,
            )),
        );
      }
      return;
    }
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/voice_${_uuid.v4()}.m4a';
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 128000),
      path: path,
    );
    _recordTimer?.cancel();
    setState(() {
      _recording = true;
      _recordedReady = false;
      _recordedPath = path;
      _recordElapsed = 0;
      _levels = List.filled(24, 0.15);
    });
    _recordTimer = Timer.periodic(const Duration(milliseconds: 200), (_) async {
      if (!_recording) return;
      final amp = await _recorder.getAmplitude();
      final next = math.min(1.0, (amp.current + 50) / 50).clamp(0.1, 1.0);
      if (!mounted) return;
      setState(() {
        _recordElapsed += 0.2;
        if (_recordElapsed >= maxChatVoiceSeconds) {
          _stopRecording();
          return;
        }
        _levels = [..._levels.skip(1), next.toDouble()];
      });
    });
    HapticFeedback.lightImpact();
  }

  Future<void> _stopRecording() async {
    if (!_recording) return;
    _recordTimer?.cancel();
    final path = await _recorder.stop();
    if (!mounted) return;
    setState(() {
      _recording = false;
      _recordedReady = path != null && path.isNotEmpty;
      _recordedPath = path ?? _recordedPath;
    });
  }

  Future<void> _cancelRecording() async {
    _recordTimer?.cancel();
    if (_recording) await _recorder.stop();
    setState(() {
      _recording = false;
      _recordedReady = false;
      _recordedPath = null;
      _recordElapsed = 0;
      _levels = const [];
    });
  }

  Future<void> _sendRecording() async {
    final path = _recordedPath;
    if (path == null || _sending) return;
    setState(() => _sending = true);
    try {
      final messageId = _uuid.v4();
      await widget.onSendMedia(
        type: ChatMessageType.voice,
        file: File(path),
        extension: 'm4a',
        messageId: messageId,
        duration: _recordSeconds.clamp(1, maxChatVoiceSeconds),
        replyTo: widget.replyTo,
      );
      widget.onCancelReply?.call();
      await _cancelRecording();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickAttachment() async {
    final choice = await showMediaSourceSheet(context);
    if (choice == null || !mounted) return;
    final PickedMedia? picked;
    try {
      picked = await pickFromChoice(
        choice,
        maxVideo: const Duration(seconds: maxChatVideoSeconds),
      );
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(err))),
        );
      }
      return;
    }
    if (picked == null || !mounted) return;

    setState(() => _sending = true);
    try {
      final messageId = _uuid.v4();
      await widget.onSendMedia(
        type: picked.isVideo ? ChatMessageType.video : ChatMessageType.photo,
        file: File(picked.file.path),
        extension: picked.extension,
        messageId: messageId,
        duration: picked.durationSeconds,
        replyTo: widget.replyTo,
      );
      widget.onCancelReply?.call();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.replyTo != null)
              Container(
                width: double.infinity,
                color: AppColors.background,
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Row(
                  children: [
                    Container(
                      width: 3,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            savedChatText(widget.replyTo!.senderName),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            savedChatText(widget.replyPreview ?? widget.replyTo!.preview),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: widget.onCancelReply,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            if (_recording || _recordedReady)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _recording ? Icons.mic : Icons.graphic_eq,
                              color: AppColors.danger,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Row(
                                children: [
                                  for (final level in _levels)
                                    Expanded(
                                      child: Container(
                                        margin: const EdgeInsets.symmetric(horizontal: 1),
                                        height: 8 + level * 24,
                                        decoration: BoxDecoration(
                                          color: AppColors.primary.withValues(alpha: 0.55),
                                          borderRadius: BorderRadius.circular(2),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${(_recordSeconds ~/ 60).toString().padLeft(1, '0')}:${(_recordSeconds % 60).toString().padLeft(2, '0')}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _cancelRecording,
                      icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                    ),
                    if (_recordedReady)
                      IconButton.filled(
                        onPressed: _sending ? null : _sendRecording,
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(48, 48),
                        ),
                        icon: const Icon(Icons.send_rounded),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: l10n.addAPhotoOrVideo,
                    onPressed: _sending || _recording ? null : _pickAttachment,
                    style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                    icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: maxChatMessageLength,
                      enabled: !_recording && !_recordedReady,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendText(),
                      decoration: InputDecoration(
                        hintText: l10n.message,
                        counterText: '',
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (_controller.text.trim().isEmpty && !_recordedReady)
                    GestureDetector(
                      onLongPressStart: (_) => _startRecording(),
                      onLongPressEnd: (_) => _stopRecording(),
                      child: IconButton.filled(
                        tooltip: _recording ? l10n.stopRecording : l10n.recordAVoiceMessage,
                        // Tap to start and tap to stop, or hold while talking.
                        onPressed: _recording ? _stopRecording : _startRecording,
                        style: IconButton.styleFrom(
                          backgroundColor:
                              _recording ? AppColors.danger : AppColors.primary,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(48, 48),
                        ),
                        icon: Icon(_recording ? Icons.mic : Icons.mic_none),
                      ),
                    )
                  else if (!_recordedReady)
                    IconButton.filled(
                      tooltip: l10n.send,
                      onPressed: _sending ? null : _sendText,
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 48),
                      ),
                      icon: _sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ChatMessageBubble extends StatefulWidget {
  const ChatMessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    required this.showStamp,
    required this.selfUid,
    required this.onReply,
    required this.onReact,
    required this.onJumpToReply,
    this.onReport,
  });

  final ChatMessageModel message;
  final bool isMine;
  final bool showStamp;
  final String selfUid;
  final VoidCallback onReply;
  final void Function(String emoji) onReact;
  final void Function(String messageId) onJumpToReply;
  final VoidCallback? onReport;

  @override
  State<ChatMessageBubble> createState() => _ChatMessageBubbleState();
}

class _ChatMessageBubbleState extends State<ChatMessageBubble> {
  double _dragDx = 0;

  Future<void> _showReactions() async {
    final emoji = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.react, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final e in chatReactionEmojis)
                    InkWell(
                      onTap: () => Navigator.pop(ctx, e),
                      borderRadius: BorderRadius.circular(24),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Text(e, style: const TextStyle(fontSize: 28)),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.reply),
                title: Text(l10n.reply),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onReply();
                },
              ),
              if (widget.onReport case final onReport?)
                ListTile(
                  leading: const Icon(Icons.flag_outlined, color: AppColors.dangerText),
                  title: Text(
                    l10n.report,
                    style: const TextStyle(color: AppColors.dangerText),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    onReport();
                  },
                ),
            ],
          ),
        ),
      ),
    );
    if (emoji != null) widget.onReact(emoji);
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final isMine = widget.isMine;
    final time = TimeOfDay.fromDateTime(
      DateTime.fromMillisecondsSinceEpoch(message.createdAt),
    ).format(context);
    final color = isMine ? AppColors.primary : Colors.white;
    final textColor = isMine ? Colors.white : AppColors.textPrimary;

    return GestureDetector(
      onHorizontalDragUpdate: (d) {
        if (d.delta.dx > 0) {
          setState(() => _dragDx = (_dragDx + d.delta.dx).clamp(0, 56));
        }
      },
      onHorizontalDragEnd: (_) {
        if (_dragDx > 40) widget.onReply();
        setState(() => _dragDx = 0);
      },
      onLongPress: _showReactions,
      child: Transform.translate(
        offset: Offset(_dragDx, 0),
        child: Align(
          alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.78,
            ),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(
                crossAxisAlignment:
                    isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  if (widget.showStamp)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        time,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(16),
                        topRight: const Radius.circular(16),
                        bottomLeft: Radius.circular(isMine ? 16 : 4),
                        bottomRight: Radius.circular(isMine ? 4 : 16),
                      ),
                      border: isMine
                          ? null
                          : Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (message.replyTo != null)
                          InkWell(
                            onTap: () =>
                                widget.onJumpToReply(message.replyTo!.messageId),
                            child: Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: (isMine ? Colors.white : AppColors.primary)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border(
                                  left: BorderSide(
                                    color: isMine ? Colors.white70 : AppColors.accent,
                                    width: 3,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    savedChatText(message.replyTo!.senderName),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                      color: textColor,
                                    ),
                                  ),
                                  Text(
                                    savedChatText(message.replyTo!.preview),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: textColor.withValues(alpha: 0.85),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        _MessageBody(message: message, textColor: textColor),
                      ],
                    ),
                  ),
                  if (message.reactions.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      children: [
                        for (final entry in message.reactions.entries)
                          if (entry.value.isNotEmpty)
                            InkWell(
                              onTap: () => widget.onReact(entry.key),
                              borderRadius: BorderRadius.circular(12),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: entry.value.contains(widget.selfUid)
                                        ? AppColors.accent
                                        : const Color(0xFFE5E7EB),
                                  ),
                                ),
                                child: Text(
                                  '${entry.key} ${entry.value.length}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    isMine
                        ? (message.read ? l10n.read(time) : l10n.sent(time))
                        : time,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageBody extends StatelessWidget {
  const _MessageBody({required this.message, required this.textColor});

  final ChatMessageModel message;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    switch (message.type) {
      case ChatMessageType.text:
        return Text(
          savedMessageText(message.text),
          style: TextStyle(color: textColor, fontSize: 16, height: 1.3),
        );
      case ChatMessageType.voice:
        return _VoicePlayer(url: message.url, duration: message.duration, color: textColor);
      case ChatMessageType.photo:
        return _PhotoMessage(url: message.url);
      case ChatMessageType.video:
        return _VideoMessage(url: message.url, thumbnailUrl: message.thumbnailUrl);
    }
  }
}

class _VoicePlayer extends StatefulWidget {
  const _VoicePlayer({
    required this.url,
    required this.duration,
    required this.color,
  });

  final String url;
  final int duration;
  final Color color;

  @override
  State<_VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<_VoicePlayer> {
  final _player = AudioPlayer();
  Duration _position = Duration.zero;
  Duration _total = Duration.zero;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final total = await _player.setUrl(widget.url);
      _player.positionStream.listen((p) {
        if (mounted) setState(() => _position = p);
      });
      if (mounted) {
        setState(() {
          _total = total ?? Duration(seconds: widget.duration);
          _ready = true;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalMs = _total.inMilliseconds == 0
        ? widget.duration * 1000
        : _total.inMilliseconds;
    final progress = totalMs == 0 ? 0.0 : _position.inMilliseconds / totalMs;
    return SizedBox(
      width: 220,
      child: Row(
        children: [
          IconButton(
            onPressed: !_ready
                ? null
                : () async {
                    if (_player.playing) {
                      await _player.pause();
                    } else {
                      await _player.play();
                    }
                    setState(() {});
                  },
            icon: Icon(
              _player.playing ? Icons.pause_circle_filled : Icons.play_circle_filled,
              color: widget.color,
              size: 36,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: widget.color.withValues(alpha: 0.2),
                    color: widget.color,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_position.inSeconds}s / ${widget.duration > 0 ? widget.duration : _total.inSeconds}s',
                  style: TextStyle(color: widget.color, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoMessage extends StatelessWidget {
  const _PhotoMessage({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        showDialog<void>(
          context: context,
          builder: (_) => Dialog(
            insetPadding: const EdgeInsets.all(12),
            child: InteractiveViewer(
              child: CachedNetworkImage(imageUrl: url, fit: BoxFit.contain),
            ),
          ),
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: CachedNetworkImage(
          imageUrl: url,
          width: 220,
          height: 220,
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}

class _VideoMessage extends StatefulWidget {
  const _VideoMessage({required this.url, required this.thumbnailUrl});

  final String url;
  final String thumbnailUrl;

  @override
  State<_VideoMessage> createState() => _VideoMessageState();
}

class _VideoMessageState extends State<_VideoMessage> {
  VideoPlayerController? _controller;
  bool _playing = false;

  Future<void> _toggle() async {
    if (_controller == null) {
      final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      try {
        await c.initialize();
      } catch (_) {
        // Not awaited: it never completes for a player that failed to load.
        unawaited(c.dispose());
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.thisVideoCannotBePlayedOn),
            ),
          );
        }
        return;
      }
      if (!mounted) {
        await c.dispose();
        return;
      }
      _controller = c;
      await c.play();
      setState(() => _playing = true);
      c.addListener(() {
        if (mounted) setState(() {});
      });
      return;
    }
    if (_controller!.value.isPlaying) {
      await _controller!.pause();
      setState(() => _playing = false);
    } else {
      await _controller!.play();
      setState(() => _playing = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      height: 220,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: _controller != null && _controller!.value.isInitialized
                ? AspectRatio(
                    aspectRatio: _controller!.value.aspectRatio,
                    child: VideoPlayer(_controller!),
                  )
                : widget.thumbnailUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: widget.thumbnailUrl,
                        width: 220,
                        height: 220,
                        fit: BoxFit.cover,
                      )
                    : Container(color: Colors.black12),
          ),
          IconButton(
            onPressed: _toggle,
            icon: Icon(
              _playing ? Icons.pause_circle_filled : Icons.play_circle_filled,
              size: 56,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
