import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/friendly_errors.dart';
import 'call_diagnostics.dart';

class CallPermissionDeniedException implements FriendlyException {
  @override
  String get message =>
      'FamilyLine needs your microphone, and your camera for video calls. Turn '
      'them on for FamilyLine in your phone Settings, then try again.';

  @override
  String toString() => message;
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

/// [cameraOnly] is for a call that already works and only lacks the camera.
Future<void> showCallPermissionDeniedDialog(
  BuildContext context, {
  bool cameraOnly = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(
        cameraOnly ? 'Turn on your camera' : 'Turn on your microphone',
      ),
      content: Text(
        cameraOnly
            ? 'FamilyLine needs your camera so your family can see you. Tap Open '
                'Settings and turn it on. Your phone may end this call when you do.'
            : 'FamilyLine needs your microphone so your family can hear you, and '
                'your camera for video calls. Tap Open Settings and turn them on.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Not now'),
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

Future<void> showCallErrorDialog(BuildContext context, Object error) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('The call didn’t start'),
      content: Text(describeCallError(error)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
