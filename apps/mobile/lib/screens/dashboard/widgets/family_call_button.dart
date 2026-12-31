import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/call_session_model.dart';
import '../../../providers/call_provider.dart';
import '../../../services/call_permissions.dart';
import 'home_action_button.dart';
import 'member_actions.dart';

class FamilyCallButton extends StatelessWidget {
  const FamilyCallButton({super.key});

  @override
  Widget build(BuildContext context) {
    return HomeActionButton(
      icon: Icons.phone,
      label: l10n.callEveryone,
      background: AppColors.primary,
      foreground: Colors.white,
      onPressed: () => showSheetThenAct(
        context,
        (_) => _FamilyCallSheet(start: (screen, type) => _start(screen, type)),
      ),
    );
  }

  Future<void> _start(
    BuildContext context,
    CallType type,
  ) async {
    // Home may have changed while the sheet was open, so not the button's own ref.
    final container = ProviderScope.containerOf(context, listen: false);
    // ignore: avoid_print
    print('[FamilyCall] start type=${type.name}');
    try {
      final granted = await requestCallMediaPermissions(
        video: type == CallType.video,
      );
      // ignore: avoid_print
      print('[FamilyCall] media permissions granted=$granted');

      if (!granted) {
        if (context.mounted) await showCallPermissionDeniedDialog(context);
        return;
      }

      await container.read(callQueueProvider.notifier).startFamilyCall(type);
      if (context.mounted) context.push('/call-queue');
    } catch (e, stack) {
      // ignore: avoid_print
      print('Call error: $e');
      // ignore: avoid_print
      print('Stack: $stack');
      if (context.mounted) {
        showCallErrorDialog(context, e);
      }
    }
  }
}

/// Asks for voice or video first, so one wrong tap never rings the whole family.
class _FamilyCallSheet extends StatelessWidget {
  const _FamilyCallSheet({required this.start});

  final void Function(BuildContext screen, CallType type) start;

  @override
  Widget build(BuildContext context) {
    Widget choice(CallType type, IconData icon, String label, Color color) => Expanded(
          child: ElevatedButton.icon(
            onPressed: () =>
                Navigator.pop<SheetAction>(context, (screen) => start(screen, type)),
            icon: Icon(icon),
            label: Text(label),
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              minimumSize: const Size(0, 56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
          ),
        );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 28, 24, 24 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.callEveryone,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(l10n.callsEachPersonInTurn, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 20),
          Row(
            children: [
              choice(CallType.voice, Icons.phone, l10n.call, AppColors.voiceCallText),
              const SizedBox(width: 12),
              choice(CallType.video, Icons.videocam, l10n.video, AppColors.videoCall),
            ],
          ),
        ],
      ),
    );
  }
}
