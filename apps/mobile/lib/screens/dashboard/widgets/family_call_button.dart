import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/theme.dart';
import '../../../models/call_session_model.dart';
import '../../../providers/call_provider.dart';
import '../../../services/call_permissions.dart';

class FamilyCallButton extends ConsumerWidget {
  const FamilyCallButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Call Entire Family',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              'Ring each member one at a time until someone answers.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _start(context, ref, CallType.voice),
                    icon: const Icon(Icons.phone),
                    label: const Text('Voice'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.voiceCall,
                      minimumSize: const Size(0, 48),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _start(context, ref, CallType.video),
                    icon: const Icon(Icons.videocam),
                    label: const Text('Video'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.videoCall,
                      minimumSize: const Size(0, 48),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _start(
    BuildContext context,
    WidgetRef ref,
    CallType type,
  ) async {
    // ignore: avoid_print
    print('[FamilyCall] start type=${type.name}');
    try {
      final cameraStatus = await Permission.camera.request();
      final micStatus = await Permission.microphone.request();
      // ignore: avoid_print
      print('[FamilyCall] camera=$cameraStatus mic=$micStatus');

      if (cameraStatus.isDenied || micStatus.isDenied) {
        if (context.mounted) await showCallPermissionDeniedDialog(context);
        return;
      }

      await ref.read(callQueueProvider.notifier).startFamilyCall(type);
      if (context.mounted) context.push('/call-queue');
    } catch (e, stack) {
      // ignore: avoid_print
      print('Call error: $e');
      // ignore: avoid_print
      print('Stack: $stack');
      if (context.mounted) {
        showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Call Error'),
            content: Text('$e'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    }
  }
}
