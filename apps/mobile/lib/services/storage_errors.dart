// Plain-language explanations for Firebase Storage failures. Pure Dart so it
// can be unit tested without a device or Firebase.

import '../core/friendly_errors.dart';
import '../l10n/l10n.dart';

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
          ? l10n.photoAndVideoStorageIsNot
          : l10n.weCouldntFinishSendingThatPlease;
    case 'unauthorized':
    case 'unauthenticated':
      return l10n.youCantAddThatHereSign;
    case 'quota-exceeded':
      return l10n.familylinesPhotoAndVideoStorageIs;
    case 'retry-limit-exceeded':
    case 'network-request-failed':
      return l10n.theConnectionWasLostCheckYour;
    case 'canceled':
      return l10n.sendingWasCancelled;
    default:
      return l10n.weCouldntSendThatPleaseTry;
  }
}
