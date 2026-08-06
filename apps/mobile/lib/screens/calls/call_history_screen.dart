import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../providers/call_provider.dart';
import '../../providers/members_provider.dart';

class CallHistoryScreen extends ConsumerWidget {
  const CallHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(callHistoryProvider);
    final members = ref.watch(groupMembersProvider).valueOrNull ?? [];

    return Scaffold(
      appBar: AppBar(title: const Text('Recent Calls')),
      body: historyAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (calls) {
          if (calls.isEmpty) {
            return const Center(child: Text('No calls yet.'));
          }

          final grouped = _groupCalls(calls);

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: grouped.length,
            itemBuilder: (_, i) {
              final entry = grouped[i];
              if (entry.isFamilyQueue) {
                return _FamilyCallTile(
                  sessions: entry.sessions,
                  onCallBack: (session) => _callBack(ref, session, members),
                );
              }
              final session = entry.sessions.first;
              return _CallTile(
                session: session,
                onTap: () => _callBack(ref, session, members),
              );
            },
          );
        },
      ),
    );
  }

  void _callBack(
    WidgetRef ref,
    CallSessionModel session,
    List<dynamic> members,
  ) {
    // Direct callback handled via dashboard contact list pattern
  }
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
      final queueCalls =
          calls.where((c) => c.queueSessionId == call.queueSessionId).toList();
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
    final name = session.callerName.isNotEmpty
        ? session.callerName
        : session.receiverName ?? 'Unknown';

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
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text('Missed', style: TextStyle(color: AppColors.danger, fontSize: 12)),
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
            subtitle: Text(
              '${widget.sessions.length} members · $answered answered',
            ),
            trailing: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
          ),
          if (_expanded)
            for (final s in widget.sessions)
              ListTile(
                dense: true,
                title: Text(s.receiverName ?? 'Member'),
                subtitle: Text(s.status.name.replaceAll('_', ' ')),
                trailing: IconButton(
                  icon: const Icon(Icons.phone, color: AppColors.voiceCall),
                  onPressed: () => widget.onCallBack(s),
                ),
              ),
        ],
      ),
    );
  }
}
