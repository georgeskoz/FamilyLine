import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

class CallPermissionDeniedException implements Exception {
  @override
  String toString() =>
      'Camera and microphone permission are required to start a call.';
}

/// Requests microphone access, plus camera access for video calls only.
/// Voice calls must not be blocked by a denied camera permission.
///
/// Requests wait their turn: iOS rejects one made while another is on screen.
Future<bool> requestCallMediaPermissions({bool video = true}) {
  final result =
      _previousRequest.then((_) => _requestMediaPermissions(video: video));
  _previousRequest = result.then((_) {}, onError: (_) {});
  return result;
}

Future<void> _previousRequest = Future.value();

Future<bool> _requestMediaPermissions({required bool video}) async {
  final microphone = await Permission.microphone.request();
  if (!video) return microphone.isGranted;
  final camera = await Permission.camera.request();
  return camera.isGranted && microphone.isGranted;
}

Future<bool> ensureCallMediaPermissions(
  BuildContext context, {
  bool video = true,
}) async {
  final granted = await requestCallMediaPermissions(video: video);
  if (!granted && context.mounted) {
    await showCallPermissionDeniedDialog(context);
  }
  return granted;
}

Future<void> showCallPermissionDeniedDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Permissions needed'),
      content: const Text(
        'FamilyLine needs microphone (and camera for video) access to start a call. '
        'Please allow both permissions in Settings and try again.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
            openAppSettings();
          },
          child: const Text('Open Settings'),
        ),
      ],
    ),
  );
}

void showCallErrorDialog(BuildContext context, Object error) {
  showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Call Error'),
      content: Text('Could not start call: $error'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
