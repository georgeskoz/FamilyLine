import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../models/family_group_model.dart';
import '../../models/family_member_model.dart';
import '../../providers/call_provider.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../services/auth_service.dart';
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
  String _number = '';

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
                ButtonSegment(value: 1, label: Text('Keypad')),
                ButtonSegment(value: 2, label: Text('Recent')),
              ],
              selected: {_tab},
              onSelectionChanged: (value) => setState(() => _tab = value.first),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: switch (_tab) {
              1 => _keypad(contacts),
              2 => _recent(historyAsync, contacts),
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
              ? 'FamilyLine internet call'
              : 'FamilyLine call · $phone',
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

  Widget _keypad(List<FamilyMemberModel> contacts) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#'];
    final match = _matchMember(contacts, _number);
    final named = _query.isEmpty ? <FamilyMemberModel>[] : _filterPeople(contacts);
    return Column(
      children: [
        Text(
          _number.isEmpty ? 'Find family by number' : _number,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 4, 24, 8),
          child: Text(
            'Calls stay in FamilyLine over Wi‑Fi or data. This will not dial the Phone app or use long-distance minutes.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
        if (match != null || named.isNotEmpty)
          SizedBox(
            height: 72,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                if (match != null) _matchChip(match),
                for (final member in named.where((m) => m.uid != match?.uid)) _matchChip(member),
              ],
            ),
          ),
        Expanded(
          child: GridView.count(
            crossAxisCount: 3,
            childAspectRatio: 1.7,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            children: [
              for (final key in keys)
                TextButton(
                  onPressed: () => setState(() => _number += key),
                  child: Text(key, style: const TextStyle(fontSize: 28)),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: 'Delete',
                onPressed: _number.isEmpty
                    ? null
                    : () => setState(() => _number = _number.substring(0, _number.length - 1)),
                icon: const Icon(Icons.backspace_outlined),
              ),
              FloatingActionButton(
                heroTag: 'dial-voice',
                backgroundColor: AppColors.voiceCall,
                onPressed: _number.isEmpty ? null : () => _dial(contacts, CallType.voice),
                child: const Icon(Icons.phone, color: Colors.white),
              ),
              FloatingActionButton(
                heroTag: 'dial-video',
                backgroundColor: AppColors.videoCall,
                onPressed: _number.isEmpty ? null : () => _dial(contacts, CallType.video),
                child: const Icon(Icons.videocam, color: Colors.white),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _matchChip(FamilyMemberModel member) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        avatar: const Icon(Icons.person, size: 18),
        label: Text(member.displayName),
        onPressed: () => _startMemberCall(member, CallType.voice),
      ),
    );
  }

  Widget _recent(AsyncValue<List<CallSessionModel>> historyAsync, List<FamilyMemberModel> contacts) {
    return historyAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => const Padding(
        padding: EdgeInsets.all(24),
        child: Text('Recent calls are still loading. You can call from People or the keypad.'),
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
                  onCallBack: (session) => _callBack(session, contacts),
                )
              else
                _CallTile(
                  session: entry.sessions.first,
                  onTap: () => _callBack(entry.sessions.first, contacts),
                ),
          ],
        );
      },
    );
  }

  Future<void> _dial(List<FamilyMemberModel> contacts, CallType type) async {
    final match = _matchMember(contacts, _number);
    if (match != null) {
      await _startMemberCall(match, type);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'FamilyLine only calls people in your family groups, over the internet. '
          'It will not dial a regular phone number or use minutes.',
        ),
      ),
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
    if (member == null) return;
    await _startMemberCall(member, session.type);
  }

  Future<void> _startMemberCall(FamilyMemberModel member, CallType type) async {
    final granted = await ensureCallMediaPermissions(context);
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
          SnackBar(content: Text('Could not start the call. $e')),
        );
      }
    }
  }
}

String _digitsOnly(String value) => value.replaceAll(RegExp(r'\D'), '');

FamilyMemberModel? _matchMember(List<FamilyMemberModel> members, String number) {
  final digits = _digitsOnly(number);
  if (digits.length < 7) return null;
  final tail = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  for (final member in members) {
    final phone = _digitsOnly(member.phone ?? '');
    if (phone.isEmpty) continue;
    final phoneTail = phone.length > 10 ? phone.substring(phone.length - 10) : phone;
    if (phoneTail == tail) return member;
  }
  return null;
}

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
  const _CallTile({required this.session, required this.onTap});

  final CallSessionModel session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final missed = session.status == CallSessionStatus.noAnswer;
    final name = session.callerName.isNotEmpty ? session.callerName : session.receiverName ?? 'Unknown';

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
        title: Text(name),
        subtitle: Text(timeago.format(DateTime.fromMillisecondsSinceEpoch(session.startedAt))),
        trailing: missed
            ? const Text('Missed', style: TextStyle(color: AppColors.danger, fontSize: 12))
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
    required this.onCallBack,
  });

  final List<CallSessionModel> sessions;
  final void Function(CallSessionModel) onCallBack;

  @override
  State<_FamilyCallTile> createState() => _FamilyCallTileState();
}

class _FamilyCallTileState extends State<_FamilyCallTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final answered = widget.sessions.where((s) => s.status == CallSessionStatus.active).length;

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
                title: Text(session.receiverName ?? 'Member'),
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
