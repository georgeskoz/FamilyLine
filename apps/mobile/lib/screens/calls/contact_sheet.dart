import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../models/family_member_model.dart';
import '../../providers/groups_provider.dart';
import '../../services/phone_contacts.dart';
import '../dashboard/widgets/group_action_sheets.dart';
import '../dashboard/widgets/member_actions.dart';
import '../dashboard/widgets/member_card.dart';

/// The ways to reach someone from the phone's contacts.
Future<void> showContactSheet(
  BuildContext context,
  PhoneContact contact,
  FamilyMemberModel? relative,
) {
  return showSheetThenAct(
    context,
    (_) => _ContactSheet(contact: contact, relative: relative),
  );
}

/// Opens the Phone or Messages app, or says that this phone has none.
Future<void> openPhoneApp(BuildContext context, Uri uri) async {
  final open = ProviderScope.containerOf(context, listen: false).read(openUriProvider);
  final messenger = ScaffoldMessenger.of(context);
  if (!await open(uri)) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          uri.scheme == 'tel'
              ? 'This device can’t call that number.'
              : 'This device can’t send that message.',
        ),
      ),
    );
  }
}

/// Two equal ways to tell someone about FamilyLine: call them with the phone,
/// or text them the download link and family code, already written.
class ReachOutButtons extends ConsumerWidget {
  const ReachOutButtons({super.key, required this.number});

  final String number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invite = tellAboutAppMessage(ref.watch(selectedGroupProvider));
    final style = ElevatedButton.styleFrom(
      minimumSize: const Size(0, 56),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            style: style.copyWith(
              backgroundColor: const WidgetStatePropertyAll(AppColors.voiceCallText),
            ),
            onPressed: () => openPhoneApp(context, phoneCallUri(number)),
            icon: const Icon(Icons.phone),
            label: Text('Call', semanticsLabel: 'Call $number'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton.icon(
            style: style,
            onPressed: () => openPhoneApp(context, textMessageUri(invite, number: number)),
            icon: const Icon(Icons.sms_outlined),
            label: Text('Text invite', semanticsLabel: 'Text an invite to $number'),
          ),
        ),
      ],
    );
  }
}

class _ContactSheet extends ConsumerWidget {
  const _ContactSheet({required this.contact, required this.relative});

  final PhoneContact contact;
  final FamilyMemberModel? relative;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void finish(SheetAction action) => Navigator.pop(context, action);
    final relative = this.relative;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            contact.label,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          if (relative != null) ...[
            const Text('Free on FamilyLine'),
            const SizedBox(height: 8),
            MemberCard(
              member: relative,
              onMessage: () => finish((screen) => openChatWith(screen, relative)),
              onVoiceCall: () => finish((screen) => callMember(screen, relative, CallType.voice)),
              onVideoCall: () => finish((screen) => callMember(screen, relative, CallType.video)),
            ),
          ] else ...[
            const Text(
              'Not in your family on FamilyLine yet. Call them to tell them about it, '
              'or text them the download link.',
            ),
            for (final number in contact.numbers) ...[
              const SizedBox(height: 16),
              if (contact.name.isNotEmpty) ...[
                Text(number, style: const TextStyle(fontSize: 17)),
                const SizedBox(height: 8),
              ],
              ReachOutButtons(number: number),
            ],
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => Share.share(tellAboutAppMessage(ref.read(selectedGroupProvider))),
              icon: const Icon(Icons.ios_share),
              label: const Text('Send invite another way'),
            ),
          ],
          if (relative != null) ...[
            const SizedBox(height: 16),
            const Text(
              'With your phone plan',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          for (final number in contact.numbers)
            Row(
              children: [
                Expanded(child: Text(number, style: const TextStyle(fontSize: 17))),
                IconButton(
                  onPressed: () => finish((screen) => openPhoneApp(screen, phoneCallUri(number))),
                  tooltip: 'Call $number',
                  color: AppColors.voiceCallText,
                  constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
                  icon: const Icon(Icons.phone),
                ),
                IconButton(
                  onPressed: () =>
                      finish((screen) => openPhoneApp(screen, textMessageUri('', number: number))),
                  tooltip: 'Text $number',
                  color: AppColors.primary,
                  constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
                  icon: const Icon(Icons.sms),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
