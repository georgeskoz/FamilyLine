import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../models/family_member_model.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../providers/safety_provider.dart';
import '../../services/auth_service.dart';
import '../../services/phone_contacts.dart';
import '../../services/phone_directory.dart';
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

/// Every way to reach a number that isn't a relative's: free on FamilyLine if
/// someone uses it there, else [ReachOutButtons].
class NumberActions extends ConsumerWidget {
  const NumberActions({super.key, required this.number, required this.who, this.act});

  final String number;

  /// Who this phone knows the number as.
  final String who;

  /// Runs a call. A sheet closes first; by default it runs on this screen.
  final void Function(SheetAction action)? act;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lookup = ref.watch(numberLookupProvider(number));
    if (lookup.isLoading) {
      return const SizedBox(
        height: 96,
        child: Center(child: CircularProgressIndicator(semanticsLabel: 'Checking FamilyLine')),
      );
    }
    final person = lookup.valueOrNull;
    if (person == null) {
      final code =
          ref.watch(selectedGroupProvider) == null ? '' : ' and your family code';
      return _column([
        _note(
          lookup.hasError
              ? 'We couldn’t check whether $who is on FamilyLine. Call with your phone '
                  'plan, or text them the download link$code.'
              : 'We couldn’t find $who on FamilyLine. Call with your phone plan, or text '
                  'them the download link$code.',
        ),
        ReachOutButtons(number: number),
      ]);
    }

    if (person.uid == ref.watch(authStateProvider).valueOrNull?.uid) {
      return _note('This is your own number.');
    }
    final name = person.displayName.isEmpty ? 'Someone' : person.displayName;
    final planCall = TextButton(
      onPressed: () => openPhoneApp(context, phoneCallUri(number)),
      child: const Text('Use my phone plan instead'),
    );
    if (ref.watch(blockedUidsProvider).contains(person.uid)) {
      return _column([
        _note('You blocked $name. To call them on FamilyLine, unblock them in Settings.'),
        planCall,
      ]);
    }

    final relative = ref
        .watch(relativesProvider)
        .where((member) => member.uid == person.uid)
        .firstOrNull;
    void call(CallType type) {
      void action(BuildContext screen) => relative != null
          ? callMember(screen, relative, type)
          : callPerson(screen, person, type);
      act != null ? act!(action) : action(context);
    }

    return _column([
      _note('$name uses this number on FamilyLine, so this call is free.'),
      ElevatedButton.icon(
        onPressed: () => call(CallType.voice),
        icon: const Icon(Icons.phone),
        label: const Text('Free call'),
      ),
      OutlinedButton.icon(
        onPressed: () => call(CallType.video),
        icon: const Icon(Icons.videocam),
        label: const Text('Free video call'),
      ),
      planCall,
    ]);
  }

  Widget _note(String text) => Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: AppColors.textSecondary),
      );

  Widget _column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final child in children) ...[child, const SizedBox(height: 8)],
        ],
      );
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
            for (final number in contact.numbers) ...[
              const SizedBox(height: 16),
              if (contact.name.isNotEmpty) ...[
                Text(number, style: const TextStyle(fontSize: 17)),
                const SizedBox(height: 8),
              ],
              NumberActions(
                number: number,
                who: contact.name.isEmpty ? 'this number' : contact.name,
                act: finish,
              ),
            ],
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
