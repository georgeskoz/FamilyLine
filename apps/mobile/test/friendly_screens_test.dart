import 'package:familyline/models/family_member_model.dart';
import 'package:familyline/screens/dashboard/widgets/member_card.dart';
import 'package:familyline/widgets/date_of_birth_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('each family member has labelled message, call and video buttons',
      (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(_app(MemberCard(
      member: const FamilyMemberModel(
        id: 'a',
        groupId: 'g',
        uid: 'a',
        displayName: 'Samir Haddad',
        relationship: Relationship.sibling,
      ),
      onMessage: () => tapped.add('message'),
      onVoiceCall: () => tapped.add('call'),
      onVideoCall: () => tapped.add('video'),
    )));

    await tester.tap(find.text('Message'));
    await tester.tap(find.text('Call'));
    await tester.tap(find.text('Video'));
    expect(tapped, ['message', 'call', 'video']);
  });

  testWidgets('date of birth is chosen, shown in words and stored as yyyy-MM-dd',
      (tester) async {
    var value = '1956-03-14';
    await tester.pumpWidget(_app(StatefulBuilder(
      builder: (_, setState) => DateOfBirthField(
        value: value,
        onChanged: (v) => setState(() => value = v),
      ),
    )));
    expect(find.text('March 14, 1956'), findsOneWidget);

    await tester.tap(find.byType(DateOfBirthField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1957'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(value, '1957-03-20');
    expect(find.text('March 20, 1957'), findsOneWidget);
  });

  testWidgets('a date that was typed wrong in the past does not break the picker',
      (tester) async {
    await tester.pumpWidget(_app(DateOfBirthField(value: '14/03/56', onChanged: (_) {})));
    await tester.tap(find.byType(DateOfBirthField));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('OK'), findsOneWidget);
  });
}
