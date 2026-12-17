import 'package:familyline/services/storage_errors.dart';
import 'package:flutter_test/flutter_test.dart';

const _bucket = 'familyline-51af8.firebasestorage.app';

void main() {
  group('storageErrorMessage', () {
    test('object-not-found on upload points at a missing bucket', () {
      final msg = storageErrorMessage(
        code: 'object-not-found',
        stage: StorageStage.upload,
        bucket: _bucket,
      );
      expect(msg, contains(_bucket));
      expect(msg, contains('Get started'));
      expect(msg, contains('(object-not-found)'));
    });

    test('object-not-found on getDownloadURL is described differently', () {
      final msg = storageErrorMessage(
        code: 'object-not-found',
        stage: StorageStage.downloadUrl,
        bucket: _bucket,
      );
      expect(msg, contains('afterwards'));
      expect(msg, isNot(contains('Get started')));
    });

    test('unauthorized mentions Storage rules', () {
      final msg = storageErrorMessage(
        code: 'unauthorized',
        stage: StorageStage.upload,
        bucket: _bucket,
      );
      expect(msg, contains('rules'));
    });

    test('network errors ask the user to retry', () {
      final msg = storageErrorMessage(
        code: 'retry-limit-exceeded',
        stage: StorageStage.upload,
        bucket: _bucket,
      );
      expect(msg, contains('try again'));
    });

    test('unknown codes keep the code and plugin detail', () {
      final msg = storageErrorMessage(
        code: 'unknown',
        stage: StorageStage.upload,
        bucket: _bucket,
        detail: 'Something odd.',
      );
      expect(msg, contains('Something odd.'));
      expect(msg, contains('(unknown)'));
    });
  });

  test('StorageUploadException prints just its message', () {
    const e = StorageUploadException('Upload failed.', code: 'x');
    expect(e.toString(), 'Upload failed.');
  });
}
