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

/// Texts the download link and family code, already written, to a number.
class _TextInviteButton extends ConsumerWidget {
  const _TextInviteButton({required this.number});

  final String number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invite = tellAboutAppMessage(ref.watch(selectedGroupProvider));
    return ElevatedButton.icon(
      onPressed: () async {
        final messenger = ScaffoldMessenger.of(context);
        if (await ref.read(openUriProvider)(textMessageUri(invite, number: number))) return;
        messenger.showSnackBar(
          const SnackBar(content: Text('This device can’t send that message.')),
        );
      },
      icon: const Icon(Icons.sms_outlined),
      label: Text('Text invite', semanticsLabel: 'Text an invite to $number'),
    );
  }
}

/// Reaches a number that isn't a relative's: a free call if someone uses it on
/// FamilyLine, else an invite. FamilyLine never places phone-plan calls.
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
    if (!lookup.hasValue || lookup.hasError) {
      return _column([
        _note('We couldn’t check whether $who is on FamilyLine. Please try again in a moment.'),
        OutlinedButton.icon(
          onPressed: () => ref.invalidate(numberLookupProvider(number)),
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
        ),
        _TextInviteButton(number: number),
      ]);
    }
    final (:result, :person) = lookup.requireValue;
    if (result == LookupResult.incomplete) {
      return _note(
        'Use the whole phone number, with + and the country code if it’s in another country. '
        'For emergency numbers, use your phone’s own Phone app.',
      );
    }
    if (person == null) {
      final code = ref.watch(selectedGroupProvider) == null ? '' : ' and your family code';
      return _column([
        _note(
          result == LookupResult.familyOnly
              ? 'You can call people in your families. To add $who, text them the download '
                  'link$code.'
              : 'We couldn’t find $who on FamilyLine, so you can’t call them here yet. Text '
                  'them the download link$code. If they already have the app, ask them to add '
                  'their number in Settings.',
        ),
        _TextInviteButton(number: number),
      ]);
    }

    if (person.uid == ref.watch(authStateProvider).valueOrNull?.uid) {
      return _note('This is your own number.');
    }
    final name = person.displayName.isEmpty ? 'Someone' : person.displayName;
    if (ref.watch(blockedUidsProvider).contains(person.uid)) {
      return _note('You blocked $name. To call them, unblock them in Settings.');
    }

    final relative =
        ref.watch(relativesProvider).where((member) => member.uid == person.uid).firstOrNull;
    void call(CallType type) {
      void action(BuildContext screen) =>
          relative != null ? callMember(screen, relative, type) : callPerson(screen, person, type);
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
        ],
      ),
    );
  }
}
