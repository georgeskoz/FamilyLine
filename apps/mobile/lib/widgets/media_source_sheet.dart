import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

enum MediaChoice { takePhoto, photoLibrary, recordVideo, videoLibrary }

class PickedMedia {
  const PickedMedia({required this.file, required this.isVideo, required this.extension});

  final XFile file;
  final bool isVideo;
  final String extension;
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

Future<PickedMedia?> pickFromChoice(
  MediaChoice? choice, {
  Duration? maxVideo,
  int imageQuality = 85,
}) async {
  if (choice == null) return null;
  final picker = ImagePicker();
  final isVideo = choice == MediaChoice.recordVideo || choice == MediaChoice.videoLibrary;
  final fromCamera = choice == MediaChoice.takePhoto || choice == MediaChoice.recordVideo;
  final source = fromCamera ? ImageSource.camera : ImageSource.gallery;

  final XFile? file;
  if (isVideo) {
    file = await picker.pickVideo(source: source, maxDuration: maxVideo);
  } else {
    file = await picker.pickImage(
      source: source,
      imageQuality: imageQuality,
      preferredCameraDevice: CameraDevice.front,
    );
  }
  if (file == null) return null;
  return PickedMedia(
    file: file,
    isVideo: isVideo,
    extension: fileExtension(file.path, video: isVideo),
  );
}
