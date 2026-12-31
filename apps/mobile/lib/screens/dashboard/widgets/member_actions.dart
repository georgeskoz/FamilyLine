import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/profile_image.dart';
import '../../../models/call_session_model.dart';
import '../../../models/family_member_model.dart';
import '../../../providers/call_provider.dart';
import '../../../providers/groups_provider.dart';
import '../../../services/call_permissions.dart';
import '../../../services/phone_directory.dart';

/// Something to do on the screen behind a sheet, once the sheet has closed.
typedef SheetAction = void Function(BuildContext screen);

/// Shows a sheet that may close with a [SheetAction], then runs it.
Future<void> showSheetThenAct(BuildContext context, WidgetBuilder builder) async {
  // The widget that opened this may be gone once the sheet closes.
  final screen = Navigator.of(context).context;
  final action = await showModalBottomSheet<SheetAction>(
    context: context,
    isScrollControlled: true,
    builder: builder,
  );
  if (action != null && screen.mounted) action(screen);
}

/// Calls a relative and shows the calling screen.
Future<void> callMember(BuildContext context, FamilyMemberModel member, CallType type) {
  return _call(context, type, (container) {
    // A call belongs to the family being shown, so show the one they share.
    if (container.read(selectedGroupProvider)?.id != member.groupId) {
      container.read(selectedGroupIdProvider.notifier).state = member.groupId;
    }
    return container
        .read(callQueueProvider.notifier)
        .startDirectCall(member: member, type: type);
  });
}

/// Calls someone outside the family and shows the calling screen.
Future<void> callPerson(BuildContext context, DirectoryPerson person, CallType type) {
  return _call(
    context,
    type,
    (container) => container.read(callQueueProvider.notifier).startNumberCall(person, type),
  );
}

Future<void> _call(
  BuildContext context,
  CallType type,
  Future<void> Function(ProviderContainer container) start,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  // ignore: avoid_print
  print('[MemberActions] call tapped type=${type.name}');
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

    await start(container);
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
      if (linkablePhoto(member.photoURL).isNotEmpty) 'photo': member.photoURL!,
      'groupId': member.groupId,
    },
  );
  context.push(uri.toString());
}
