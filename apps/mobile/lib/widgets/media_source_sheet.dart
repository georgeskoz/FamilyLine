import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:video_player/video_player.dart';

import '../core/friendly_errors.dart';

/// Why a photo or video could not be picked, worded for the person using the app.
class MediaPickException implements FriendlyException {
  const MediaPickException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// Matches the limit in storage.rules.
const maxMediaBytes = 500 * 1024 * 1024;

enum MediaChoice { takePhoto, photoLibrary, recordVideo, videoLibrary }

class PickedMedia {
  const PickedMedia({
    required this.file,
    required this.isVideo,
    required this.extension,
    this.bytes,
    this.durationSeconds = 0,
  });

  final XFile file;
  final bool isVideo;
  final String extension;
  final Uint8List? bytes;

  /// Length of a video, or 0 when it is a photo or could not be measured.
  final int durationSeconds;
}

String fileExtension(String path, {required bool video}) {
  final name = path.split(RegExp(r'[\\/]')).last.toLowerCase();
  final dot = name.lastIndexOf('.');
  if (dot > 0 && dot < name.length - 1) {
    final ext = name.substring(dot + 1);
    if (RegExp(r'^[a-z0-9]{2,4}$').hasMatch(ext)) return ext;
  }
  return video ? 'mp4' : 'jpg';
}

Future<MediaChoice?> showMediaSourceSheet(
  BuildContext context, {
  bool videos = true,
}) {
  return showModalBottomSheet<MediaChoice>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => MediaSourceSheet(
      videos: videos,
      onSelected: (choice) => Navigator.pop(ctx, choice),
    ),
  );
}

class MediaSourceSheet extends StatelessWidget {
  const MediaSourceSheet({
    super.key,
    required this.onSelected,
    this.videos = true,
  });

  final ValueChanged<MediaChoice> onSelected;
  final bool videos;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => onSelected(MediaChoice.takePhoto),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose a photo'),
            onTap: () => onSelected(MediaChoice.photoLibrary),
          ),
          if (videos) ...[
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('Record a video'),
              onTap: () => onSelected(MediaChoice.recordVideo),
            ),
            ListTile(
              leading: const Icon(Icons.video_library_outlined),
              title: const Text('Choose a video'),
              onTap: () => onSelected(MediaChoice.videoLibrary),
            ),
          ],
        ],
      ),
    );
  }
}

/// Only the camera needs permission. The system photo picker shares just the
/// chosen item, so it works even when library access was refused.
Future<void> _ensureCameraPermission({required bool video}) async {
  if (!(await Permission.camera.request()).isGranted) {
    throw const MediaPickException(
      'FamilyLine cannot use the camera. Turn on Camera for FamilyLine in '
      'your phone Settings, then try again.',
    );
  }
  if (video && !(await Permission.microphone.request()).isGranted) {
    throw const MediaPickException(
      'FamilyLine cannot record sound. Turn on Microphone for FamilyLine in '
      'your phone Settings, then try again.',
    );
  }
}

Future<int> _videoSeconds(File file) async {
  final controller = VideoPlayerController.file(file);
  try {
    await controller.initialize().timeout(const Duration(seconds: 5));
    return (controller.value.duration.inMilliseconds / 1000).ceil();
  } catch (_) {
    return 0;
  } finally {
    // Not awaited: it never completes for a player that failed to load.
    unawaited(controller.dispose());
  }
}

Future<XFile> _persistPickedFile(XFile file, {required bool video}) async {
  final size = await file.length();
  if (size == 0) {
    throw const MediaPickException('That file is empty. Please pick it again.');
  }
  if (size >= maxMediaBytes) {
    throw const MediaPickException(
      'That file is too large. The limit is 500 MB, so try a shorter video.',
    );
  }
  final ext = fileExtension(file.path, video: video);
  final dest = File(
    '${Directory.systemTemp.path}/familyline_${DateTime.now().millisecondsSinceEpoch}.$ext',
  );
  // Copied on disk, because a long video may not fit in memory.
  await File(file.path).copy(dest.path);
  return XFile(dest.path, mimeType: file.mimeType, name: dest.uri.pathSegments.last);
}

Future<PickedMedia?> pickFromChoice(
  MediaChoice? choice, {
  Duration? maxVideo,
  int imageQuality = 85,
}) async {
  if (choice == null) return null;
  final picker = ImagePicker();
  final isVideo = choice == MediaChoice.recordVideo || choice == MediaChoice.videoLibrary;
  final fromCamera = choice == MediaChoice.takePhoto || choice == MediaChoice.recordVideo;
  if (fromCamera) await _ensureCameraPermission(video: isVideo);

  final source = fromCamera ? ImageSource.camera : ImageSource.gallery;

  final XFile? picked;
  if (isVideo) {
    picked = await picker.pickVideo(source: source, maxDuration: maxVideo);
  } else {
    picked = await picker.pickImage(
      source: source,
      imageQuality: imageQuality,
      preferredCameraDevice: CameraDevice.front,
      requestFullMetadata: false,
    );
  }
  if (picked == null) return null;

  final persisted = await _persistPickedFile(picked, video: isVideo);
  final bytes = isVideo ? null : await persisted.readAsBytes();
  return PickedMedia(
    file: persisted,
    isVideo: isVideo,
    extension: fileExtension(persisted.path, video: isVideo),
    bytes: bytes,
    durationSeconds: isVideo ? await _videoSeconds(File(persisted.path)) : 0,
  );
}

/// Returns true to keep, false to retake, null to cancel.
Future<bool?> confirmCapturedPhoto(BuildContext context, Uint8List bytes) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return AlertDialog(
        title: const Text('Use this photo?'),
        content: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(bytes, fit: BoxFit.cover),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Take again'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Use photo'),
          ),
        ],
      );
    },
  );
}
