import 'package:familyline/models/family_group_model.dart';
import 'package:familyline/models/family_member_model.dart';
import 'package:familyline/models/call_session_model.dart';
import 'package:familyline/models/user_model.dart';
import 'package:familyline/providers/call_provider.dart';
import 'package:familyline/providers/groups_provider.dart';
import 'package:familyline/providers/members_provider.dart';
import 'package:familyline/screens/calls/call_history_screen.dart';
import 'package:familyline/screens/calls/keypad_screen.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:familyline/services/phone_contacts.dart';
import 'package:familyline/services/phone_directory.dart';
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
      PhoneContact(name: 'Nadia', numbers: ['+1 514 555 0188']),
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

const _me = UserModel(
  uid: 'me',
  displayName: 'Me',
  phone: '+1 514 555 0100',
  email: '',
  photoURL: '',
  role: UserRole.member,
  createdAt: 0,
);

/// Maria is on FamilyLine, in another family.
class _FakeDirectory extends Fake implements FirestoreService {
  final asked = <String>[];
  bool offline = false;

  @override
  Future<DirectoryPerson?> findByPhoneNumber(String number) async {
    asked.add(number);
    if (offline) throw Exception('offline');
    return number == '+15145550177'
        ? DirectoryPerson(uid: 'maria', displayName: 'Maria K', number: number)
        : null;
  }
}

Future<List<Uri>> _open(
  WidgetTester tester,
  _FakePhoneBook book, {
  String at = '/calls',
  bool inFamily = true,
  _FakeDirectory? directory,
  UserModel me = _me,
  List<CallSessionModel> history = const [],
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
      callHistoryProvider.overrideWith((_) => Stream.value(history)),
      currentUserProfileProvider.overrideWith((_) => Stream.value(me)),
      firestoreServiceProvider.overrideWithValue(directory ?? _FakeDirectory()),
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

  testWidgets('a contact who is new can only be texted the invite', (tester) async {
    final opened = await _open(tester, _FakePhoneBook(ContactsAccess.all));
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nadia'));
    await tester.pumpAndSettle();

    expect(find.text('Call'), findsNothing);
    await tester.tap(find.text('Text invite'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), startsWith('sms:+15145550188'));
    expect(opened.single.toString(), contains('ABC234'));
    expect(opened.single.toString(), contains(Uri.encodeComponent('https://')));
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

  testWidgets('the keypad can invite any number', (tester) async {
    final opened = await _open(tester, _FakePhoneBook(ContactsAccess.notAsked));
    await tester.tap(find.text('Keypad'));
    await tester.pumpAndSettle();

    await tester.longPress(find.widgetWithText(InkWell, '0'));
    await _dial(tester, '96131234567');
    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.pumpAndSettle();
    expect(find.text('+9613123456'), findsOneWidget);

    expect(find.text('Call'), findsNothing);
    await tester.tap(find.text('Text invite'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), startsWith('sms:+9613123456'));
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
    await _dial(tester, '5145550188');
    await tester.tap(find.text('Text invite'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), contains(Uri.encodeComponent('https://')));
    expect(opened.single.toString(), isNot(contains('code')));
  });

  testWidgets('someone in another family is a free call', (tester) async {
    final directory = _FakeDirectory();
    await _open(tester, _FakePhoneBook(ContactsAccess.all), directory: directory);
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    // Showing the list tells no one who is in it.
    expect(directory.asked, isEmpty);

    await tester.tap(find.text('maria Khoury'));
    await tester.pumpAndSettle();
    expect(directory.asked, ['+15145550177']);
    expect(find.textContaining('Maria K uses this number'), findsOneWidget);
    expect(find.text('Free call'), findsOneWidget);
    expect(find.text('Text invite'), findsNothing);
  });

  testWidgets('the keypad only looks up complete numbers', (tester) async {
    final directory = _FakeDirectory();
    await _open(
      tester,
      _FakePhoneBook(ContactsAccess.notAsked),
      at: '/keypad',
      directory: directory,
    );
    await _dial(tester, '514555');
    expect(directory.asked, isEmpty);
    await _dial(tester, '0177');
    expect(directory.asked, ['+15145550177']);
    expect(find.text('Free call'), findsOneWidget);
  });

  testWidgets('a child never looks up strangers', (tester) async {
    final directory = _FakeDirectory();
    await _open(
      tester,
      _FakePhoneBook(ContactsAccess.notAsked),
      at: '/keypad',
      directory: directory,
      me: const UserModel(
        uid: 'me',
        displayName: 'Me',
        phone: '',
        email: '',
        photoURL: '',
        role: UserRole.member,
        createdAt: 0,
        isMinor: true,
      ),
    );
    await _dial(tester, '5145550177');
    expect(directory.asked, isEmpty);
    expect(find.text('Text invite'), findsOneWidget);
  });

  testWidgets('a failed check is never shown as not on FamilyLine', (tester) async {
    final directory = _FakeDirectory()..offline = true;
    await _open(
      tester,
      _FakePhoneBook(ContactsAccess.notAsked),
      at: '/keypad',
      directory: directory,
    );
    await _dial(tester, '5145550177');
    expect(find.textContaining('couldn’t check'), findsOneWidget);
    expect(find.textContaining('couldn’t find'), findsNothing);

    directory.offline = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Free call'), findsOneWidget);
  });

  testWidgets('short and emergency numbers are sent to the Phone app', (tester) async {
    await _open(tester, _FakePhoneBook(ContactsAccess.notAsked), at: '/keypad');
    await _dial(tester, '911');
    expect(find.textContaining('emergency'), findsOneWidget);
    expect(find.text('Text invite'), findsNothing);
  });

  testWidgets('a stranger in Recent is marked', (tester) async {
    await _open(
      tester,
      _FakePhoneBook(ContactsAccess.notAsked),
      history: const [
        CallSessionModel(
          id: 'c',
          groupId: '',
          callerUid: 'maria',
          callerName: 'Mom',
          receiverUids: ['me'],
          type: CallType.voice,
          status: CallSessionStatus.ended,
          startedAt: 0,
        ),
      ],
    );
    await tester.tap(find.text('Recent'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not in your family'), findsOneWidget);
    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();
    expect(find.textContaining('can’t be called back'), findsOneWidget);
  });

  test('numbers are completed with the caller’s country', () {
    expect(fullPhoneNumber('(514) 555-0142', country: 'CA'), '+15145550142');
    expect(fullPhoneNumber('1 514 555 0142', country: 'US'), '+15145550142');
    expect(fullPhoneNumber('514 555 0142', country: 'US'), '+15145550142');
    expect(fullPhoneNumber('212 555 0142', country: 'CA'), '+12125550142');
    expect(fullPhoneNumber('03 123 456', country: 'LB'), '+9613123456');
    expect(fullPhoneNumber('00961 3 123 456', country: 'FR'), '+9613123456');
    expect(fullPhoneNumber('011 961 3 123 456', country: 'CA'), '+9613123456');
    expect(fullPhoneNumber('+44 (0)20 7946 0958', country: 'CA'), '+442079460958');
    for (final incomplete in ['', '911', '514555', '*69', '#31#5145550142']) {
      expect(fullPhoneNumber(incomplete, country: 'CA'), isNull, reason: incomplete);
    }
    expect(homeCountry('+961 3 123 456'), 'LB');
  });
}
