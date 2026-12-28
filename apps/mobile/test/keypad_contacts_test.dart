import 'package:familyline/models/family_group_model.dart';
import 'package:familyline/models/family_member_model.dart';
import 'package:familyline/providers/call_provider.dart';
import 'package:familyline/providers/groups_provider.dart';
import 'package:familyline/providers/members_provider.dart';
import 'package:familyline/screens/calls/call_history_screen.dart';
import 'package:familyline/screens/calls/keypad_screen.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/phone_contacts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _FakePhoneBook implements PhoneBook {
  _FakePhoneBook(this.current);

  ContactsAccess current;
  ContactsAccess answer = ContactsAccess.all;
  int reads = 0;

  @override
  Future<ContactsAccess> access() async => current;

  @override
  Future<ContactsAccess> askForAccess() async => current = answer;

  @override
  Future<void> openSettings() async {}

  @override
  Future<List<PhoneContact>> people() async {
    reads++;
    return const [
      PhoneContact(name: 'Samir', numbers: ['514-555-0142']),
      PhoneContact(name: 'maria Khoury', numbers: ['+1 514 555 0177']),
    ];
  }
}

const _samir = FamilyMemberModel(
  id: 'samir__g',
  groupId: 'g',
  uid: 'samir',
  displayName: 'Samir Haddad',
  relationship: Relationship.sibling,
  phone: '+15145550142',
);

const _family = FamilyGroupModel(
  id: 'g',
  name: 'Haddad Family',
  adminUid: 'me',
  memberUids: ['me', 'samir'],
  inviteCode: 'ABC234',
  createdAt: 0,
);

Future<List<Uri>> _open(
  WidgetTester tester,
  _FakePhoneBook book, {
  String at = '/calls',
  bool inFamily = true,
}) async {
  // An iPhone SE, the smallest iPhone the app supports.
  tester.view.physicalSize = const Size(750, 1334);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final opened = <Uri>[];
  final router = GoRouter(
    initialLocation: at,
    routes: [
      GoRoute(path: '/calls', builder: (_, __) => const CallHistoryScreen()),
      GoRoute(path: '/keypad', builder: (_, __) => const KeypadScreen()),
      GoRoute(
        path: '/conversation/:uid',
        builder: (_, state) => Text('chat ${state.pathParameters['uid']}'),
      ),
    ],
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((_) => Stream.value(null)),
      userGroupsProvider.overrideWith((_) => Stream.value([if (inFamily) _family])),
      groupMembersProvider.overrideWith((_) => Stream.value([if (inFamily) _samir])),
      relativesProvider.overrideWith((_) => [if (inFamily) _samir]),
      callHistoryProvider.overrideWith((_) => Stream.value([])),
      phoneBookProvider.overrideWithValue(book),
      openUriProvider.overrideWithValue((uri) async {
        opened.add(uri);
        return true;
      }),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return opened;
}

Future<void> _dial(WidgetTester tester, String number) async {
  for (final key in number.split('')) {
    await tester.tap(find.widgetWithText(InkWell, key));
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('contacts are only read once the person agrees', (tester) async {
    final book = _FakePhoneBook(ContactsAccess.notAsked);
    await _open(tester, book);
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    expect(book.reads, 0);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('maria Khoury'), findsOneWidget);
    // Sorted by name whatever its capitals, and relatives are marked.
    expect(
      tester.getTopLeft(find.text('maria Khoury')).dy,
      lessThan(tester.getTopLeft(find.text('Samir')).dy),
    );
    expect(find.text('On FamilyLine'), findsOneWidget);
  });

  testWidgets('someone who said no is shown the way to Settings', (tester) async {
    final book = _FakePhoneBook(ContactsAccess.notAsked)..answer = ContactsAccess.denied;
    await _open(tester, book);
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Open Settings'), findsOneWidget);
    expect(book.reads, 0);
  });

  testWidgets('a contact who is new can be called or texted the invite', (tester) async {
    final opened = await _open(tester, _FakePhoneBook(ContactsAccess.all));
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('maria Khoury'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Call'));
    await tester.tap(find.text('Text invite'));
    await tester.pumpAndSettle();
    expect(opened.first.toString(), 'tel:+15145550177');
    expect(opened.last.toString(), startsWith('sms:+15145550177'));
    expect(opened.last.toString(), contains('ABC234'));
    expect(opened.last.toString(), contains(Uri.encodeComponent('https://')));
  });

  testWidgets('a contact who is a relative can be messaged on FamilyLine', (tester) async {
    await _open(tester, _FakePhoneBook(ContactsAccess.all));
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Samir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Message'));
    await tester.pumpAndSettle();
    expect(find.text('chat samir'), findsOneWidget);
  });

  testWidgets('the keypad reaches any number', (tester) async {
    final opened = await _open(tester, _FakePhoneBook(ContactsAccess.notAsked));
    await tester.tap(find.text('Keypad'));
    await tester.pumpAndSettle();

    await tester.longPress(find.widgetWithText(InkWell, '0'));
    await _dial(tester, '96131234567');
    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.pumpAndSettle();
    expect(find.text('+9613123456'), findsOneWidget);

    await tester.tap(find.text('Call'));
    await tester.tap(find.text('Text invite'));
    await tester.pumpAndSettle();
    expect(opened.first.toString(), 'tel:+9613123456');
    expect(opened.last.toString(), startsWith('sms:+9613123456'));
  });

  testWidgets('the keypad knows a relative’s number', (tester) async {
    await _open(tester, _FakePhoneBook(ContactsAccess.notAsked), at: '/keypad');
    await _dial(tester, '5145550142');
    expect(find.text('Call Samir Haddad'), findsOneWidget);
    expect(find.text('Text invite'), findsNothing);
  });

  testWidgets('without a family the text still has the download link', (tester) async {
    final opened = await _open(
      tester,
      _FakePhoneBook(ContactsAccess.notAsked),
      at: '/keypad',
      inFamily: false,
    );
    await _dial(tester, '5145550177');
    await tester.tap(find.text('Text invite'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), contains(Uri.encodeComponent('https://')));
    expect(opened.single.toString(), isNot(contains('code')));
  });
}
