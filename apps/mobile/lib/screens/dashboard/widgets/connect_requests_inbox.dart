import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../../models/connect_request_model.dart';
import '../../../providers/groups_provider.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';

class ConnectRequestsInbox extends ConsumerWidget {
  const ConnectRequestsInbox({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(incomingConnectRequestsProvider).valueOrNull ?? [];
    if (requests.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Connection Requests',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Approve to share contacts and enable cross-family calls.',
            ),
            const SizedBox(height: 12),
            for (final request in requests) _RequestRow(request: request),
          ],
        ),
      ),
    );
  }
}

class _RequestRow extends ConsumerStatefulWidget {
  const _RequestRow({required this.request});

  final ConnectRequestModel request;

  @override
  ConsumerState<_RequestRow> createState() => _RequestRowState();
}

class _RequestRowState extends ConsumerState<_RequestRow> {
  bool _loading = false;

  Future<void> _respond(ConnectRequestStatus action) async {
    final reviewerUid = ref.read(authStateProvider).valueOrNull?.uid;
    if (reviewerUid == null) return;

    setState(() => _loading = true);
    try {
      await ref.read(firestoreServiceProvider).respondToConnectRequest(
            request: widget.request,
            action: action,
            reviewerUid: reviewerUid,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            action == ConnectRequestStatus.accepted
                ? 'Connected with ${widget.request.fromGroupName}'
                : 'Request rejected',
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.request.fromGroupName,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            'Requested by ${widget.request.requestedByName ?? 'Group admin'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: _loading ? null : () => _respond(ConnectRequestStatus.accepted),
                  child: const Text('Approve'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: _loading ? null : () => _respond(ConnectRequestStatus.rejected),
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                  child: const Text('Reject'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
