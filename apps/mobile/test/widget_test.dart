import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:familyline/core/constants.dart';
import 'package:familyline/models/family_member_model.dart';

void main() {
  test('familyMemberDocId matches web schema', () {
    expect(familyMemberDocId('uid123', 'group456'), 'uid123__group456');
  });

  test('every relationship has a name and matches the website', () {
    expect(relationshipChoiceLabels.keys, containsAll(relationshipChoices()));
    expect(relationshipChoices(), isNot(contains(Relationship.parent)));
    // Someone who chose before the list grew still sees their choice.
    expect(relationshipChoices(Relationship.parent), contains(Relationship.parent));
    expect(Relationship.fromKey('from_a_newer_app'), Relationship.other);

    final shared = File('../../packages/shared/src/relationships.ts').readAsStringSync();
    final website = {
      for (final match in RegExp(r"^  (\w+): \{ category: '(\w+)'", multiLine: true)
          .allMatches(shared))
        match[1]!: match[2]!,
    };
    String snake(String name) =>
        name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');
    expect(website, {
      for (final rel in Relationship.values) rel.key: snake(rel.category.name),
    });
  });

  test('relationship labels include admin group', () {
    expect(relationshipLabels[RelationshipCategory.admin], 'Group Admin');
  });
}
