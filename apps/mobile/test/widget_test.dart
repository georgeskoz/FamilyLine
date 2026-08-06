import 'package:flutter_test/flutter_test.dart';

import 'package:familyline/core/constants.dart';
import 'package:familyline/models/family_member_model.dart';

void main() {
  test('familyMemberDocId matches web schema', () {
    expect(familyMemberDocId('uid123', 'group456'), 'uid123__group456');
  });

  test('relationship labels include admin group', () {
    expect(relationshipLabels[Relationship.admin], 'Group Admin');
  });
}
