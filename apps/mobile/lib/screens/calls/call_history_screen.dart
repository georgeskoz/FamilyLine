import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../core/call_history.dart';
import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../models/family_group_model.dart';
import '../../models/family_member_model.dart';
import '../../providers/call_provider.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../services/auth_service.dart';
import '../../services/call_diagnostics.dart';
import '../../services/call_permissions.dart';
import '../dashboard/widgets/group_action_sheets.dart';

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
      appBar: AppBar(title: const Text('Calls')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Search people',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (value) => setState(() => _query = value.trim()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('People')),
                ButtonSegment(value: 1, label: Text('Recent')),
              ],
              selected: {_tab},
              onSelectionChanged: (value) => setState(() => _tab = value.first),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _tab == 1
                ? _recent(historyAsync, contacts, selfUid)
                : _people(groups, selected, visible),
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
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        const Text('Your groups'),
        const SizedBox(height: 8),
        if (groups.isEmpty)
          const Text('Create or join a family group to keep people here.')
        else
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
        const SizedBox(height: 16),
        Text(selected == null ? 'People' : 'In ${selected.name}'),
        const SizedBox(height: 4),
        const Text(
          'Tap call to ring them inside FamilyLine, like WhatsApp. This does not use phone minutes.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 8),
        if (contacts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_query.isEmpty
                ? 'No one else is in this group yet.'
                : 'No one matches “$_query”.'),
          )
        else
          for (final member in contacts) _personTile(member),
        const SizedBox(height: 16),
        const Text('Outside this group'),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.person_add_outlined),
                title: const Text('Add someone'),
                subtitle: Text(selected == null
                    ? 'Create a group first'
                    : 'Send an invite to ${selected.name}'),
                enabled: selected != null,
                onTap: selected == null
                    ? null
                    : () => showInviteFamilySheet(
                          context,
                          groupName: selected.name,
                          inviteCode: selected.inviteCode,
                        ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.group_add_outlined),
                title: const Text('Join another group'),
                subtitle: const Text('Use an invite code from another family'),
                onTap: () => showJoinGroupSheet(context, ref),
              ),
              if (groups.length > 1) ...[
                const Divider(height: 1),
                for (final group in groups.where((g) => g.id != selected?.id))
                  ListTile(
                    leading: const Icon(Icons.groups_outlined),
                    title: Text(group.name),
                    subtitle: const Text('Open this group to call those people'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => ref.read(selectedGroupIdProvider.notifier).state = group.id,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _personTile(FamilyMemberModel member) {
    final phone = member.phone ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppColors.primary.withValues(alpha: 0.1),
          child: Text(
            member.displayName.isEmpty ? '?' : member.displayName[0].toUpperCase(),
            style: const TextStyle(color: AppColors.primary),
          ),
        ),
        title: Text(member.displayName),
        subtitle: Text(
          phone.isEmpty
              ? 'Internet call · no minutes'
              : 'Internet call · $phone',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Voice call',
              icon: const Icon(Icons.phone, color: AppColors.voiceCall),
              onPressed: () => _startMemberCall(member, CallType.voice),
            ),
            IconButton(
              tooltip: 'Video call',
              icon: const Icon(Icons.videocam, color: AppColors.videoCall),
              onPressed: () => _startMemberCall(member, CallType.video),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recent(
    AsyncValue<List<CallSessionModel>> historyAsync,
    List<FamilyMemberModel> contacts,
    String? selfUid,
  ) {
    return historyAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => const Padding(
        padding: EdgeInsets.all(24),
        child: Text('Recent calls are still loading. You can call someone from People.'),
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
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_query.isEmpty ? 'No calls yet.' : 'No recent calls match “$_query”.'),
          );
        }
        final grouped = _groupCalls(filtered);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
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
                  onTap: () => _callBack(entry.sessions.first, contacts),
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
    if (member == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'They are not in the family you have open. Choose their family under '
            'People, then call.',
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not start the call. ${describeCallError(e)}')),
        );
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

class _CallTile extends StatelessWidget {
  const _CallTile({required this.session, required this.selfUid, required this.onTap});

  final CallSessionModel session;
  final String? selfUid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final outgoing = session.callerUid == selfUid;
    final unanswered = session.status == CallSessionStatus.noAnswer;
    final when = timeago.format(DateTime.fromMillisecondsSinceEpoch(session.startedAt));

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: AppColors.primary.withValues(alpha: 0.1),
          child: Icon(
            session.type == CallType.video ? Icons.videocam : Icons.phone,
            color: AppColors.primary,
          ),
        ),
        title: Text(callPeerName(session, selfUid)),
        subtitle: Text('${outgoing ? 'You called' : 'They called'} · $when'),
        trailing: unanswered
            ? Text(
                outgoing ? 'No answer' : 'Missed',
                style: const TextStyle(color: AppColors.danger, fontSize: 12),
              )
            : Icon(
                session.type == CallType.video ? Icons.videocam : Icons.phone,
                color: AppColors.voiceCall,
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
            title: const Text('Family Call'),
            subtitle: Text('${widget.sessions.length} members · $answered answered'),
            trailing: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
          ),
          if (_expanded)
            for (final session in widget.sessions)
              ListTile(
                dense: true,
                title: Text(callPeerName(session, widget.selfUid)),
                subtitle: Text(session.status.name.replaceAll('_', ' ')),
                trailing: IconButton(
                  icon: const Icon(Icons.phone, color: AppColors.voiceCall),
                  onPressed: () => widget.onCallBack(session),
                ),
              ),
        ],
      ),
    );
  }
}
