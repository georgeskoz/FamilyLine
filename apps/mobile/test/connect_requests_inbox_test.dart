import 'package:familyline/models/connect_request_model.dart';
import 'package:familyline/providers/groups_provider.dart';
import 'package:familyline/screens/dashboard/widgets/connect_requests_inbox.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a family admin can only decline a link request', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        incomingConnectRequestsProvider.overrideWith(
          (ref) => Stream.value(const [
            ConnectRequestModel(
              id: 'a_b',
              fromGroupId: 'a',
              fromGroupName: 'Khoury Family',
              toGroupId: 'b',
              toGroupName: 'Haddad Family',
              targetInviteCode: 'ABC234',
              status: ConnectRequestStatus.pending,
              createdAt: 0,
            ),
          ]),
        ),
      ],
      child: const MaterialApp(home: Scaffold(body: ConnectRequestsInbox())),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Khoury Family'), findsOneWidget);
    expect(find.textContaining('FamilyLine support'), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);
    expect(find.byType(ElevatedButton), findsNothing);
  });
}
