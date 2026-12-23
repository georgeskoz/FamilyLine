import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/friendly_errors.dart';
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
              'A family wants to link with yours',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            const Text(
              'FamilyLine support checks and approves links. Once approved, both families can '
              'see and call each other. If you don’t want this, tap Decline.',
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

  Future<void> _decline() async {
    final reviewerUid = ref.read(authStateProvider).valueOrNull?.uid;
    if (reviewerUid == null) return;

    setState(() => _loading = true);
    try {
      await ref.read(firestoreServiceProvider).respondToConnectRequest(
            request: widget.request,
            action: ConnectRequestStatus.rejected,
            reviewerUid: reviewerUid,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('You declined ${widget.request.fromGroupName}'),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyError(err)),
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
            'Asked by ${widget.request.requestedByName ?? 'their family admin'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _loading ? null : _decline,
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Decline'),
          ),
        ],
      ),
    );
  }
}
