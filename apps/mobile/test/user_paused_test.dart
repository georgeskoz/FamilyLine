import 'package:familyline/models/user_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('either way of recording a suspension pauses the account', () {
    expect(UserModel.fromFirestore({'suspended': true}, 'u').isPaused, isTrue);
    expect(UserModel.fromFirestore({'status': 'suspended'}, 'u').isPaused, isTrue);
    expect(UserModel.fromFirestore({'status': 'active', 'suspended': false}, 'u').isPaused, isFalse);
    expect(UserModel.fromFirestore({}, 'u').isPaused, isFalse);
  });
}
