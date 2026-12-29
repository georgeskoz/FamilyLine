import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../core/call_history.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../models/call_session_model.dart';
import '../../models/family_group_model.dart';
import '../../models/family_member_model.dart';
import '../../models/report_model.dart';
import '../../providers/call_provider.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../services/auth_service.dart';
import '../../services/call_permissions.dart';
import '../../services/phone_directory.dart';
import '../../widgets/safety_actions.dart';
import '../dashboard/widgets/group_action_sheets.dart';
import '../dashboard/widgets/member_actions.dart';
import '../dashboard/widgets/member_card.dart';
import 'contacts_tab.dart';

class CallHistoryScreen extends ConsumerStatefulWidget {
  const CallHistoryScreen({super.key});

  @override
  ConsumerState<CallHistoryScreen> createState() => _CallHistoryScreenState();
}

class _CallHistoryScreenState extends ConsumerState<CallHistoryScreen> {
  final _search = TextEditingController();
  String _query = '';
  int _tab = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final historyAsync = ref.watch(callHistoryProvider);
    final groups = ref.watch(userGroupsProvider).valueOrNull ?? [];
    final selected = ref.watch(selectedGroupProvider);
    final members = ref.watch(groupMembersProvider).valueOrNull ?? [];
    final selfUid = ref.watch(authStateProvider).valueOrNull?.uid;
    final contacts = members.where((member) => member.uid != selfUid).toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    final visible = _filterPeople(contacts);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(l10n.calls)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/keypad'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.dialpad),
        label: Text(l10n.keypad),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.searchPeople,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (value) => setState(() => _query = value.trim()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<int>(
              expandedInsets: EdgeInsets.zero,
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 0, label: Text(l10n.family)),
                ButtonSegment(value: 2, label: Text(l10n.contacts)),
                ButtonSegment(value: 1, label: Text(l10n.recent)),
              ],
              selected: {_tab},
              onSelectionChanged: (value) => setState(() => _tab = value.first),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: switch (_tab) {
              1 => _recent(historyAsync, contacts, selfUid),
              2 => ContactsTab(query: _query),
              _ => _people(groups, selected, visible),
            },
          ),
        ],
      ),
    );
  }

  List<FamilyMemberModel> _filterPeople(List<FamilyMemberModel> contacts) {
    if (_query.isEmpty) return contacts;
    final q = _query.toLowerCase();
    final digits = _digitsOnly(_query);
    return contacts.where((member) {
      if (member.displayName.toLowerCase().contains(q)) return true;
      final phone = _digitsOnly(member.phone ?? '');
      return digits.length >= 3 && phone.contains(digits);
    }).toList();
  }

  Widget _people(
    List<FamilyGroupModel> groups,
    FamilyGroupModel? selected,
    List<FamilyMemberModel> contacts,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: [
        if (groups.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final group in groups)
                ChoiceChip(
                  label: Text(group.name),
                  selected: group.id == selected?.id,
                  onSelected: (_) => ref.read(selectedGroupIdProvider.notifier).state = group.id,
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (selected == null)
          _EmptyNote(l10n.joinOrStartAFamilyOn)
        else if (contacts.isNotEmpty) ...[
          for (final member in contacts)
            MemberCard(
              member: member,
              onVoiceCall: () => _startMemberCall(member, CallType.voice),
              onVideoCall: () => _startMemberCall(member, CallType.video),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.callsAreFreeAndGoOver,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
        ] else if (_query.isNotEmpty)
          _EmptyNote(l10n.noOneMatches(_query))
        else ...[
          _EmptyNote(l10n.itsJustYouSoFarInvite),
          ElevatedButton.icon(
            onPressed: () => showInviteFamilySheet(
              context,
              groupName: selected.name,
              inviteCode: selected.inviteCode,
            ),
            icon: const Icon(Icons.person_add_alt_1),
            label: Text(l10n.inviteSomeone),
          ),
        ],
      ],
    );
  }

  Widget _recent(
    AsyncValue<List<CallSessionModel>> historyAsync,
    List<FamilyMemberModel> contacts,
    String? selfUid,
  ) {
    return historyAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => _EmptyNote(
        l10n.weCouldntLoadYourRecentCalls,
      ),
      data: (calls) {
        final filtered = _query.isEmpty
            ? calls
            : calls.where((call) {
                final q = _query.toLowerCase();
                return call.callerName.toLowerCase().contains(q) ||
                    (call.receiverName ?? '').toLowerCase().contains(q);
              }).toList();
        if (filtered.isEmpty) {
          return _EmptyNote(
            _query.isEmpty
                ? l10n.noCallsYetChooseFamilyTo
                : l10n.noRecentCallsMatch(_query),
          );
        }
        final grouped = _groupCalls(filtered);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
          children: [
            for (final entry in grouped)
              if (entry.isFamilyQueue)
                _FamilyCallTile(
                  sessions: entry.sessions,
                  selfUid: selfUid,
                  onCallBack: (session) => _callBack(session, contacts),
                )
              else
                _CallTile(
                  session: entry.sessions.first,
                  selfUid: selfUid,
                  onCallBack: () => _callBack(entry.sessions.first, contacts),
                ),
          ],
        );
      },
    );
  }

  Future<void> _callBack(CallSessionModel session, List<FamilyMemberModel> contacts) async {
    FamilyMemberModel? member;
    for (final contact in contacts) {
      if (contact.uid == session.receiverUid || contact.uid == session.callerUid) {
        member = contact;
        break;
      }
    }
    if (member == null && session.isOutsideFamily) {
      final outgoing = session.receiverUid != ref.read(authStateProvider).valueOrNull?.uid;
      final name = (outgoing ? session.receiverName : session.callerName) ?? '';
      final number = outgoing ? session.receiverNumber : session.callerNumber;
      if (number == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.cantBeCalledBackHereBecause(name.isEmpty ? l10n.they : name),
            ),
          ),
        );
        return;
      }
      await callPerson(
        context,
        DirectoryPerson(
          uid: outgoing ? session.receiverUid! : session.callerUid,
          displayName: name,
          number: number,
        ),
        session.type,
      );
      return;
    }
    if (member == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.theyreInAnotherFamilyChooseThat,
          ),
        ),
      );
      return;
    }
    await _startMemberCall(member, session.type);
  }

  Future<void> _startMemberCall(FamilyMemberModel member, CallType type) async {
    final granted = await ensureCallMediaPermissions(
      context,
      video: type == CallType.video,
    );
    if (!granted || !mounted) return;
    try {
      await ref.read(callQueueProvider.notifier).startDirectCall(member: member, type: type);
      final active = ref.read(activeCallProvider);
      if (active != null && mounted) {
        context.push('/call/${active.id}?role=caller');
      }
    } catch (e) {
      if (mounted) {
        await showCallErrorDialog(context, e);
      }
    }
  }
}

String _digitsOnly(String value) => value.replaceAll(RegExp(r'\D'), '');

class _CallEntry {
  _CallEntry({required this.sessions, required this.isFamilyQueue});

  final List<CallSessionModel> sessions;
  final bool isFamilyQueue;
}

List<_CallEntry> _groupCalls(List<CallSessionModel> calls) {
  final entries = <_CallEntry>[];
  final seenQueues = <String>{};

  for (final call in calls) {
    if (call.queueSessionId != null) {
      if (seenQueues.contains(call.queueSessionId)) continue;
      seenQueues.add(call.queueSessionId!);
      final queueCalls = calls.where((c) => c.queueSessionId == call.queueSessionId).toList();
      entries.add(_CallEntry(sessions: queueCalls, isFamilyQueue: true));
    } else {
      entries.add(_CallEntry(sessions: [call], isFamilyQueue: false));
    }
  }
  return entries;
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
    );
  }
}

class _CallBackButton extends StatelessWidget {
  const _CallBackButton({required this.name, required this.type, required this.onPressed});

  final String name;
  final CallType type;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final video = type == CallType.video;
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: video ? AppColors.videoCall : AppColors.voiceCallText,
        minimumSize: const Size(48, 48),
      ),
      icon: Icon(video ? Icons.videocam : Icons.phone),
      label: Text(
        video ? l10n.video : l10n.call,
        semanticsLabel: video ? l10n.videoCallName(name) : l10n.callName(name),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _CallTile extends StatelessWidget {
  const _CallTile({
    required this.session,
    required this.selfUid,
    required this.onCallBack,
  });

  final CallSessionModel session;
  final String? selfUid;
  final VoidCallback onCallBack;

  @override
  Widget build(BuildContext context) {
    final outgoing = session.callerUid == selfUid;
    final unanswered = session.answeredAt == null && session.status.isOver;
    final what = unanswered
        ? (outgoing
            ? l10n.theyDidntAnswer
            : session.status == CallSessionStatus.noAnswer
                ? l10n.missedCall
                : l10n.youDidntAnswer)
        : (outgoing ? l10n.youCalled : l10n.theyCalled);
    final when = timeago.format(DateTime.fromMillisecondsSinceEpoch(session.startedAt));
    final name = callPeerName(session, selfUid);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 16, right: 4),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          '$what · $when${session.isOutsideFamily ? l10n.notInYourFamilyLine : ''}',
          style: TextStyle(
            color: unanswered && !outgoing ? AppColors.dangerText : AppColors.textSecondary,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _CallBackButton(name: name, type: session.type, onPressed: onCallBack),
            if (session.isOutsideFamily)
              SafetyMenu(
                target: ReportTarget.person(
                  uid: outgoing ? session.receiverUid ?? '' : session.callerUid,
                  name: name,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FamilyCallTile extends StatefulWidget {
  const _FamilyCallTile({
    required this.sessions,
    required this.selfUid,
    required this.onCallBack,
  });

  final List<CallSessionModel> sessions;
  final String? selfUid;
  final void Function(CallSessionModel) onCallBack;

  @override
  State<_FamilyCallTile> createState() => _FamilyCallTileState();
}

class _FamilyCallTileState extends State<_FamilyCallTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final answered = widget.sessions.where((s) => s.answeredAt != null).length;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          ListTile(
            onTap: () => setState(() => _expanded = !_expanded),
            leading: const CircleAvatar(
              backgroundColor: AppColors.accent,
              child: Icon(Icons.groups, color: Colors.white),
            ),
            title: Text(l10n.callToEveryone),
            subtitle: Text(
              answered == 0 ? l10n.noOneAnswered : l10n.answeredCount(answered),
            ),
            trailing: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
          ),
          if (_expanded)
            for (final session in widget.sessions)
              ListTile(
                dense: true,
                title: Text(callPeerName(session, widget.selfUid)),
                subtitle: Text(session.answeredAt != null ? l10n.answered : l10n.didntAnswer),
                trailing: _CallBackButton(
                  name: callPeerName(session, widget.selfUid),
                  type: session.type,
                  onPressed: () => widget.onCallBack(session),
                ),
              ),
        ],
      ),
    );
  }
}
