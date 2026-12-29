import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../l10n/l10n.dart';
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
          SnackBar(content: Text(l10n.thisDeviceCantSendThatMessage)),
        );
      },
      icon: const Icon(Icons.sms_outlined),
      label: Text(l10n.textInvite, semanticsLabel: l10n.textAnInviteTo(number)),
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
      return SizedBox(
        height: 96,
        child: Center(child: CircularProgressIndicator(semanticsLabel: l10n.checkingFamilyline)),
      );
    }
    if (!lookup.hasValue || lookup.hasError) {
      return _column([
        _note(l10n.weCouldntCheckWhetherIsOn(who)),
        OutlinedButton.icon(
          onPressed: () => ref.invalidate(numberLookupProvider(number)),
          icon: const Icon(Icons.refresh),
          label: Text(l10n.tryAgain),
        ),
        _TextInviteButton(number: number),
      ]);
    }
    final (:result, :person) = lookup.requireValue;
    if (result == LookupResult.incomplete) {
      return _note(
        l10n.useTheWholePhoneNumberWith,
      );
    }
    if (person == null) {
      final code = ref.watch(selectedGroupProvider) == null ? '' : l10n.andYourFamilyCode;
      return _column([
        _note(
          result == LookupResult.familyOnly
              ? l10n.youCanCallPeopleInYour(who, code)
              : l10n.weCouldntFindOnFamilylineSo(who, code),
        ),
        _TextInviteButton(number: number),
      ]);
    }

    if (person.uid == ref.watch(authStateProvider).valueOrNull?.uid) {
      return _note(l10n.thisIsYourOwnNumber);
    }
    final name = person.displayName.isEmpty ? l10n.someone : person.displayName;
    if (ref.watch(blockedUidsProvider).contains(person.uid)) {
      return _note(l10n.youBlockedToCallThemUnblock(name));
    }

    final relative =
        ref.watch(relativesProvider).where((member) => member.uid == person.uid).firstOrNull;
    void call(CallType type) {
      void action(BuildContext screen) =>
          relative != null ? callMember(screen, relative, type) : callPerson(screen, person, type);
      act != null ? act!(action) : action(context);
    }

    return _column([
      _note(l10n.usesThisNumberOnFamilylineSo(name)),
      ElevatedButton.icon(
        onPressed: () => call(CallType.voice),
        icon: const Icon(Icons.phone),
        label: Text(l10n.freeCall),
      ),
      OutlinedButton.icon(
        onPressed: () => call(CallType.video),
        icon: const Icon(Icons.videocam),
        label: Text(l10n.freeVideoCall),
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
            Text(l10n.freeOnFamilyline),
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
                who: contact.name.isEmpty ? l10n.thisNumber : contact.name,
                act: finish,
              ),
            ],
            TextButton.icon(
              onPressed: () => Share.share(tellAboutAppMessage(ref.read(selectedGroupProvider))),
              icon: const Icon(Icons.ios_share),
              label: Text(l10n.sendInviteAnotherWay),
            ),
          ],
        ],
      ),
    );
  }
}
