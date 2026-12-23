import 'package:familyline/core/friendly_errors.dart';
import 'package:familyline/services/storage_errors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const technical = ['Firebase', 'bucket', 'rules', 'Console', 'Exception'];

  test('every storage failure is explained without technical words', () {
    for (final stage in StorageStage.values) {
      for (final code in [
        'object-not-found',
        'unauthorized',
        'quota-exceeded',
        'storage/retry-limit-exceeded',
        'canceled',
        'unknown',
        null,
      ]) {
        final message = storageErrorMessage(code: code, stage: stage);
        expect(message, endsWith('.'));
        for (final word in technical) {
          expect(message, isNot(contains(word)), reason: '$code');
        }
      }
    }
  });

  test('storage that was never switched on is not blamed on the person', () {
    expect(
      storageErrorMessage(code: 'object-not-found', stage: StorageStage.upload),
      contains('not switched on'),
    );
  });

  test('friendlyError shows the message of an upload failure', () {
    const e = StorageUploadException('That file is empty.', code: 'x');
    expect(friendlyError(e), 'That file is empty.');
  });
}
