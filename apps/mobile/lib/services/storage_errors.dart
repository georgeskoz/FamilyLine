// Plain-language explanations for Firebase Storage failures. Pure Dart so it
// can be unit tested without a device or Firebase.

import '../core/friendly_errors.dart';

enum StorageStage { upload, downloadUrl }

class StorageUploadException implements FriendlyException {
  const StorageUploadException(this.message, {this.code, this.stage});

  @override
  final String message;
  final String? code;
  final StorageStage? stage;

  @override
  String toString() => message;
}

/// What to tell the person. The code and bucket go to the log instead.
String storageErrorMessage({required String? code, required StorageStage stage}) {
  switch ((code ?? '').replaceFirst('storage/', '')) {
    case 'object-not-found':
    case 'bucket-not-found':
    case 'project-not-found':
      return stage == StorageStage.upload
          ? 'Photo and video storage is not switched on for FamilyLine yet, so '
              'nothing was sent.'
          : 'We couldn’t finish sending that. Please try again.';
    case 'unauthorized':
    case 'unauthenticated':
      return 'You can’t add that here. Sign out, sign in again, and retry.';
    case 'quota-exceeded':
      return 'FamilyLine’s photo and video storage is full for now.';
    case 'retry-limit-exceeded':
    case 'network-request-failed':
      return 'The connection was lost. Check your internet and try again.';
    case 'canceled':
      return 'Sending was cancelled.';
    default:
      return 'We couldn’t send that. Please try again.';
  }
}
