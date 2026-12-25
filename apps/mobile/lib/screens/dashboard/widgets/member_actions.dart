import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../models/call_session_model.dart';
import '../../../models/family_member_model.dart';
import '../../../providers/call_provider.dart';
import '../../../providers/groups_provider.dart';
import '../../../services/call_permissions.dart';

/// Calls a relative and shows the calling screen.
Future<void> callMember(
  BuildContext context,
  FamilyMemberModel member,
  CallType type,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  // ignore: avoid_print
  print('[MemberActions] call tapped type=${type.name} peer=${member.uid}');
  try {
    final granted = await requestCallMediaPermissions(
      video: type == CallType.video,
    );
    // ignore: avoid_print
    print('[MemberActions] media permissions granted=$granted');

    if (!granted) {
      if (context.mounted) await showCallPermissionDeniedDialog(context);
      return;
    }

    // A call belongs to the family being shown, so show the one they share.
    if (container.read(selectedGroupProvider)?.id != member.groupId) {
      container.read(selectedGroupIdProvider.notifier).state = member.groupId;
    }
    await container.read(callQueueProvider.notifier).startDirectCall(
          member: member,
          type: type,
        );
    final active = container.read(activeCallProvider);
    if (active != null && context.mounted) {
      // Show Calling screen immediately; WebRTC starts there.
      context.push('/call/${active.id}?role=caller');
    }
  } catch (e, stack) {
    // ignore: avoid_print
    print('Call error: $e');
    // ignore: avoid_print
    print('Stack: $stack');
    if (context.mounted) {
      showCallErrorDialog(context, e);
    }
  }
}

/// Opens the private chat with a relative.
void openChatWith(BuildContext context, FamilyMemberModel member) {
  final uri = Uri(
    path: '/conversation/${member.uid}',
    queryParameters: {
      'name': member.displayName,
      if ((member.photoURL ?? '').isNotEmpty) 'photo': member.photoURL!,
      'groupId': member.groupId,
    },
  );
  context.push(uri.toString());
}
