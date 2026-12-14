// Plain-language explanations for Firebase Storage failures. Pure Dart so it
// can be unit tested without a device or Firebase.

enum StorageStage { upload, downloadUrl }

class StorageUploadException implements Exception {
  const StorageUploadException(this.message, {this.code, this.stage});

  final String message;
  final String? code;
  final StorageStage? stage;

  @override
  String toString() => message;
}

String storageErrorMessage({
  required String? code,
  required StorageStage stage,
  required String bucket,
  String? detail,
}) {
  final normalized = (code ?? '').replaceFirst('storage/', '');
  final suffix = code == null || code.isEmpty ? '' : ' ($code)';
  switch (normalized) {
    case 'object-not-found':
    case 'bucket-not-found':
    case 'project-not-found':
      if (stage == StorageStage.upload) {
        return 'Upload failed: Firebase Storage bucket "$bucket" was '
            'not found, so nothing was uploaded. Storage has to be enabled '
            'for this Firebase project (Firebase Console > Storage > Get '
            'started).$suffix';
      }
      return 'Upload finished but the file could not be found at "$bucket" '
          'afterwards. Try again, and check Firebase Storage is set up for '
          'this project.$suffix';
    case 'unauthorized':
    case 'unauthenticated':
      return 'Upload was blocked by Firebase Storage rules. Make sure '
          'you are signed in and the Storage rules from the FamilyLine repo '
          'are published.$suffix';
    case 'quota-exceeded':
      return 'Upload failed: the Firebase Storage quota for this project '
          'is used up.$suffix';
    case 'retry-limit-exceeded':
    case 'network-request-failed':
      return 'Upload failed because the connection was lost. Check your '
          'internet and try again.$suffix';
    case 'canceled':
      return 'Upload was canceled.$suffix';
    case 'invalid-checksum':
      return 'Upload was corrupted in transit. Please try again.$suffix';
    default:
      final extra = detail == null || detail.isEmpty ? '' : ' $detail';
      return 'Upload failed.$extra$suffix'.replaceAll('  ', ' ');
  }
}
