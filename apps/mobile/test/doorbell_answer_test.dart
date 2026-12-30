import 'dart:async';

import 'package:familyline/core/constants.dart';
import 'package:familyline/models/doorbell_event_model.dart';
import 'package:familyline/screens/doorbell/incoming_doorbell_screen.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:familyline/services/notification_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'ghada';
  @override
  String? get displayName => 'Ghada';
}

class _Notifications extends Fake implements NotificationService {
  @override
  Future<void> cancelDoorbellAlert() async {}
}

class _Firestore extends Fake implements FirestoreService {
  final bell = StreamController<DoorbellEventModel?>.broadcast();
  final answers = <bool>[];
  final messages = <String>[];
  bool works = true;

  void show(DoorbellStatus status) => bell.add(
        DoorbellEventModel(
          id: 'bell',
          groupId: 'A',
          groupName: 'Family',
          ringerUid: 'ann',
          ringerName: 'Ann',
          createdAt: DateTime.now().millisecondsSinceEpoch,
          status: status,
        ),
      );

  @override
  Stream<DoorbellEventModel?> watchDoorbellEvent(String eventId) => bell.stream;

  /// As on a phone: the saved bell changes before the answer is confirmed.
  @override
  Future<bool> answerDoorbell({
    required String eventId,
    required String uid,
    required String displayName,
    required bool coming,
  }) async {
    answers.add(coming);
    if (!works) throw Exception('No connection');
    if (coming) show(DoorbellStatus.acknowledged);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return true;
  }

  @override
  Future<void> sendQuickReply({
    required String uid,
    required String toUid,
    required String toName,
    required String groupId,
    required String message,
  }) async =>
      messages.add('$uid to $toUid: $message');
}

void main() {
  late _Firestore service;

  /// Opens the bell on top of a chat, which is on top of Home.
  Future<GoRouter> open(WidgetTester tester) async {
    service = _Firestore();
    Widget page(String name) => Scaffold(body: Text(name));
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => page('Home')),
        GoRoute(path: '/chat', builder: (_, __) => page('Chat')),
        GoRoute(path: '/call', builder: (_, __) => page('Call')),
        GoRoute(
          path: '/doorbell',
          builder: (_, __) => const IncomingDoorbellScreen(eventId: 'bell'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firestoreServiceProvider.overrideWithValue(service),
          notificationServiceProvider.overrideWithValue(_Notifications()),
          authStateProvider.overrideWith((_) => Stream.value(_User())),
          currentUserProfileProvider.overrideWith((_) => Stream.value(null)),
        ],
        child: Consumer(
          builder: (_, ref, __) {
            ref.watch(authStateProvider);
            return MaterialApp.router(routerConfig: router);
          },
        ),
      ),
    );
    unawaited(router.push('/chat'));
    await tester.pumpAndSettle();
    unawaited(router.push('/doorbell'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    service.show(DoorbellStatus.ringing);
    await tester.pump();
    expect(find.text('Ann'), findsOneWidget);
    return router;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('"coming" closes only the bell, without an error', (tester) async {
    await open(tester);
    await tester.tap(find.text("I'm coming"));
    await settle(tester);
    expect(service.answers, [true]);
    expect(find.text('Chat'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(service.messages, ['ghada to ann: $comingMessage']);
  });

  testWidgets('"later" tells the person who rang and closes only the bell', (tester) async {
    await open(tester);
    await tester.tap(find.text('Later'));
    await settle(tester);
    expect(service.answers, [false]);
    expect(service.messages, ['ghada to ann: $laterMessage']);
    expect(find.text('Chat'), findsOneWidget);
  });

  testWidgets('an answer that was not sent can be tried again', (tester) async {
    await open(tester);
    service.works = false;
    await tester.tap(find.text("I'm coming"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('No connection'), findsOneWidget);
    service.works = true;
    await tester.tap(find.text("I'm coming"), warnIfMissed: false);
    await settle(tester);
    expect(find.text('Chat'), findsOneWidget);
  });

  testWidgets('a bell under a call waits for the call to close', (tester) async {
    final router = await open(tester);
    unawaited(router.push('/call'));
    await settle(tester);
    service.show(DoorbellStatus.acknowledged);
    await settle(tester);
    expect(find.text('Call'), findsOneWidget);
    router.pop();
    await settle(tester);
    expect(find.text('Chat'), findsOneWidget);
  });
}
