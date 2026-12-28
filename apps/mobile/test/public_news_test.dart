import 'package:familyline/models/announcement_model.dart';
import 'package:familyline/models/family_group_model.dart';
import 'package:familyline/models/user_model.dart';
import 'package:familyline/providers/groups_provider.dart';
import 'package:familyline/screens/moments/create_announcement_screen.dart';
import 'package:familyline/screens/moments/widgets/announcement_card.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'me';

  @override
  String? get displayName => 'Me';
}

AnnouncementModel _news(String title, {String family = 'other', String author = 'sam'}) =>
    AnnouncementModel(
      id: title,
      groupId: family,
      groupName: 'The $family family',
      authorUid: author,
      authorName: author,
      title: title,
      body: '',
      category: AnnouncementCategory.wedding,
      pinned: true,
      media: const [],
      createdAt: 1,
      eventDetails: const AnnouncementEventDetails(rsvpEnabled: true),
      isPublic: true,
    );

class _Firestore extends Fake implements FirestoreService {
  AnnouncementModel? saved;
  bool askedForPublicNews = false;

  @override
  Stream<List<AnnouncementModel>> watchAnnouncementsForGroups(List<String> groupIds) =>
      Stream.value([_news('Our news', family: 'mine')]);

  @override
  Stream<List<AnnouncementModel>> watchPublicAnnouncements() {
    askedForPublicNews = true;
    return Stream.value([
      _news('Our news', family: 'mine'),
      _news('Linked news', family: 'linked'),
      _news('Blocked news', author: 'blocked'),
      _news('Reported news'),
      _news('Stranger news'),
    ]);
  }

  @override
  Future<String> createAnnouncement(AnnouncementModel announcement) async {
    saved = announcement;
    return 'new';
  }
}

Future<_Firestore> _open(WidgetTester tester, Widget screen, {bool minor = false}) async {
  tester.view.physicalSize = const Size(1200, 4000);
  addTearDown(tester.view.reset);
  final firestore = _Firestore();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      firestoreServiceProvider.overrideWithValue(firestore),
      authStateProvider.overrideWith((_) => Stream.value(_User())),
      currentUserProfileProvider.overrideWith(
        (_) => Stream.value(UserModel.fromFirestore({
          'displayName': 'Me',
          'isMinor': minor,
          'blockedPeople': {'blocked': 'Blocked'},
          'hiddenContent': ['Reported news'],
        }, 'me')),
      ),
      userGroupsProvider.overrideWith((_) => Stream.value([
            FamilyGroupModel.fromFirestore({
              'name': 'Mine',
              'adminUid': 'me',
              'memberUids': ['me'],
              'connectedGroupIds': ['linked'],
            }, 'mine'),
          ])),
    ],
    child: Consumer(builder: (context, ref, _) {
      // In the app these are loaded long before the composer opens.
      ref.watch(selectedGroupProvider);
      ref.watch(authStateProvider);
      return MaterialApp(home: screen);
    }),
  ));
  await tester.pumpAndSettle();
  return firestore;
}

const _feed = Scaffold(body: SingleChildScrollView(child: AnnouncementFeedSection()));

void main() {
  testWidgets('shows public news from strangers, without the invitation', (tester) async {
    await _open(tester, _feed);
    expect(find.text('NEWS FROM OTHER FAMILIES'), findsOneWidget);
    expect(find.text('Stranger news'), findsOneWidget);
    expect(find.text('Public'), findsOneWidget);
    expect(find.text('Our news'), findsOneWidget);
    expect(find.text('Your family · Public'), findsOneWidget);
    expect(find.text('Linked news'), findsNothing);
    expect(find.text('Blocked news'), findsNothing);
    expect(find.text('Reported news'), findsNothing);
    expect(find.text('Are you coming? Tap to answer'), findsOneWidget);
  });

  testWidgets('people under 18 get no public news and no choice to post it', (tester) async {
    final firestore = await _open(tester, _feed, minor: true);
    expect(firestore.askedForPublicNews, isFalse);
    expect(find.text('Stranger news'), findsNothing);

    await _open(tester, const CreateAnnouncementScreen(), minor: true);
    expect(find.text('Who can see it?'), findsNothing);
  });

  for (final everyone in [false, true]) {
    testWidgets('news goes to ${everyone ? 'everyone when chosen' : 'the family by default'}',
        (tester) async {
      final firestore = await _open(tester, const CreateAnnouncementScreen());
      await tester.enterText(find.widgetWithText(TextField, 'Headline'), 'We are engaged');
      if (everyone) {
        await tester.tap(find.text('Everyone on FamilyLine'));
        await tester.pump();
      }
      await tester.tap(find.text(everyone ? 'Share with everyone' : 'Share with family'));
      await tester.pump();
      expect(firestore.saved!.toFirestore()['visibility'], everyone ? 'everyone' : 'family');
      tester.takeException(); // There is no router to go back with here.
    });
  }

  test('news saved before the choice existed stays with the family', () {
    expect(AnnouncementModel.fromFirestore(const {'title': 'Old'}, 'old').isPublic, isFalse);
  });
}
