import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

enum MediaChoice { takePhoto, photoLibrary, recordVideo, videoLibrary }

class PickedMedia {
  const PickedMedia({
    required this.file,
    required this.isVideo,
    required this.extension,
    this.bytes,
  });

  final XFile file;
  final bool isVideo;
  final String extension;
  final Uint8List? bytes;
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
            title: const Text('Take photo'),
            subtitle: const Text('Selfie or rear camera'),
            onTap: () => onSelected(MediaChoice.takePhoto),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Photo library'),
            onTap: () => onSelected(MediaChoice.photoLibrary),
          ),
          if (videos) ...[
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('Record video'),
              onTap: () => onSelected(MediaChoice.recordVideo),
            ),
            ListTile(
              leading: const Icon(Icons.video_library_outlined),
              title: const Text('Video library'),
              onTap: () => onSelected(MediaChoice.videoLibrary),
            ),
          ],
        ],
      ),
    );
  }
}

Future<bool> _ensurePickerPermission({required bool camera, required bool video}) async {
  if (camera) {
    final status = await Permission.camera.request();
    if (!status.isGranted) return false;
    if (video) {
      final mic = await Permission.microphone.request();
      if (!mic.isGranted) return false;
    }
    return true;
  }

  final photos = await Permission.photos.request();
  if (photos.isGranted || photos.isLimited) return true;
  final storage = await Permission.storage.request();
  return storage.isGranted;
}

Future<XFile> _persistPickedFile(XFile file, {required bool video}) async {
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty) {
    throw StateError('The camera did not return a photo.');
  }
  final ext = fileExtension(file.path, video: video);
  final dest = File(
    '${Directory.systemTemp.path}/familyline_${DateTime.now().millisecondsSinceEpoch}.$ext',
  );
  await dest.writeAsBytes(bytes, flush: true);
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
  final allowed = await _ensurePickerPermission(camera: fromCamera, video: isVideo);
  if (!allowed) return null;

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
            child: const Text('Retake'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      );
    },
  );
}
