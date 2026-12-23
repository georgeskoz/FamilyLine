import 'package:familyline/core/friendly_errors.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('wrong password and unknown email read the same, so accounts stay private', () {
    final wrong = friendlyError(FirebaseAuthException(code: 'wrong-password'));
    final unknown = friendlyError(FirebaseAuthException(code: 'user-not-found'));
    expect(wrong, unknown);
    expect(wrong, contains('don’t match'));
  });

  test('FamilyLine’s own messages are kept', () {
    expect(friendlyError(Exception('Please add a title.')), 'Please add a title.');
  });

  test('technical errors never reach the person', () {
    final denied = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
      message: 'The caller does not have permission',
    );
    expect(friendlyError(denied, fallback: 'Try later.'), 'Try later.');
    expect(friendlyError(StateError('bad'), fallback: 'Try later.'), 'Try later.');
  });

  test('losing the connection says so', () {
    final offline = FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    expect(friendlyError(offline), contains('internet connection'));
  });
}
