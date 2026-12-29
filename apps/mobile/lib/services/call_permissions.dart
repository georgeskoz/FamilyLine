import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/friendly_errors.dart';
import '../l10n/l10n.dart';
import 'call_diagnostics.dart';

class CallPermissionDeniedException implements FriendlyException {
  @override
  String get message =>
      l10n.familylineNeedsYourMicrophoneAndYour;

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
        cameraOnly ? l10n.turnOnYourCamera : l10n.turnOnYourMicrophone,
      ),
      content: Text(
        cameraOnly
            ? l10n.familylineNeedsYourCameraSoYour
            : l10n.familylineNeedsYourMicrophoneSoYour,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.notNow),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
            openAppSettings();
          },
          child: Text(l10n.openSettings),
        ),
      ],
    ),
  );
}

Future<void> showCallErrorDialog(BuildContext context, Object error) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.theCallDidntStart),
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
