import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/friendly_errors.dart';
import '../core/theme.dart';
import '../l10n/l10n.dart';
import '../models/report_model.dart';
import '../providers/safety_provider.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';

/// The "…" menu on anything another person shared: report it, or block them.
class SafetyMenu extends ConsumerWidget {
  const SafetyMenu({super.key, required this.target, this.color, this.onDone});

  final ReportTarget target;
  final Color? color;

  /// Called once the content is hidden or the person is blocked.
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(authStateProvider).valueOrNull?.uid;
    if (uid == null || uid == target.personUid) return const SizedBox.shrink();
    final blocked = ref.watch(blockedUidsProvider).contains(target.personUid);
    return PopupMenuButton<void>(
      tooltip: l10n.reportOrBlock,
      icon: Icon(Icons.more_vert, color: color),
      itemBuilder: (_) => [
        PopupMenuItem(
          onTap: () => _then(reportContent(context, target)),
          child: Text(l10n.report),
        ),
        PopupMenuItem(
          onTap: () => _then(
            blocked
                ? unblockPerson(context, target.personUid, target.personName)
                : blockPerson(context, target.personUid, target.personName),
          ),
          child: Text('${blocked ? l10n.unblock : l10n.block} ${_name(target.personName)}'),
        ),
      ],
    );
  }

  Future<void> _then(Future<bool> action) async {
    if (await action) onDone?.call();
  }
}

String _name(String name) => name.trim().isEmpty ? l10n.thisPerson : name.trim();

/// Asks why, then sends the report. False if the person changed their mind or
/// it could not be sent.
Future<bool> reportContent(BuildContext context, ReportTarget target) async {
  final answer = await showModalBottomSheet<(ReportReason, String)>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ReportSheet(target: target),
  );
  if (answer == null || !context.mounted) return false;
  final (reason, note) = answer;
  return _save(
    context,
    (service, uid) => service.sendReport(
      reporterUid: uid,
      target: target,
      reason: reason,
      note: note,
    ),
    done: l10n.thankYouFamilylineWillLookAt,
    fallback: l10n.weCouldntSendYourReportPlease,
  );
}

Future<bool> blockPerson(BuildContext context, String personUid, String personName) async {
  final name = _name(personName);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.blockQuestion(name)),
      content: Text(
        l10n.theyWontBeAbleToCallOr,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(l10n.block, style: const TextStyle(color: AppColors.dangerText)),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  return _save(
    context,
    (service, uid) => service.blockPerson(uid, personUid, name),
    done: l10n.isBlocked(name),
    fallback: l10n.weCouldntBlockPleaseTryAgain(name),
  );
}

Future<bool> unblockPerson(BuildContext context, String personUid, String personName) {
  final name = _name(personName);
  return _save(
    context,
    (service, uid) => service.unblockPerson(uid, personUid),
    done: l10n.isUnblocked(name),
    fallback: l10n.weCouldntUnblockPleaseTryAgain(name),
  );
}

Future<bool> _save(
  BuildContext context,
  Future<void> Function(FirestoreService service, String uid) work, {
  required String done,
  required String fallback,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final uid = container.read(authStateProvider).valueOrNull?.uid;
  if (uid == null) return false;
  try {
    await work(container.read(firestoreServiceProvider), uid);
    messenger.showSnackBar(SnackBar(content: Text(done)));
    return true;
  } catch (err) {
    messenger.showSnackBar(
      SnackBar(content: Text(friendlyError(err, fallback: fallback))),
    );
    return false;
  }
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.target});

  final ReportTarget target;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _note = TextEditingController();
  ReportReason? _reason;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              target.type == ReportType.person
                  ? l10n.reportName(_name(target.personName))
                  : l10n.whatsWrongWithThis,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              target.type == ReportType.message
                  ? l10n.familylineWillSeeThisOneMessage
                  : l10n.onlyFamilylineWillSeeYourReport,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            RadioGroup<ReportReason>(
              groupValue: _reason,
              onChanged: (value) => setState(() => _reason = value),
              child: Column(
                children: [
                  for (final reason in ReportReason.values)
                    RadioListTile<ReportReason>(
                      contentPadding: EdgeInsets.zero,
                      value: reason,
                      title: Text(reason.label),
                    ),
                ],
              ),
            ),
            TextField(
              controller: _note,
              maxLength: 500,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: l10n.anythingElseOptional),
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: _reason == null
                  ? null
                  : () => Navigator.pop(context, (_reason!, _note.text)),
              child: Text(l10n.sendReport),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.cancel),
            ),
          ],
        ),
      ),
    );
  }
}
