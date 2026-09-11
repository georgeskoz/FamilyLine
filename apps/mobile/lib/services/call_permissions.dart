import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

class CallPermissionDeniedException implements Exception {
  @override
  String toString() =>
      'Camera and microphone permission are required to start a call.';
}

/// Requests camera and microphone access. Returns true only if both are granted.
Future<bool> requestCallMediaPermissions() async {
  final camera = await Permission.camera.request();
  final microphone = await Permission.microphone.request();
  return camera.isGranted && microphone.isGranted;
}

Future<bool> ensureCallMediaPermissions(BuildContext context) async {
  final granted = await requestCallMediaPermissions();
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
        'FamilyLine needs camera and microphone access to start a call. '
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
