import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/app_language.dart';

/// Switches the app between English and French. Each language is written in
/// itself, so that someone who can't read the current one finds theirs.
class LanguageChoice extends ConsumerWidget {
  const LanguageChoice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      width: 240,
      child: SegmentedButton<String>(
        expandedInsets: EdgeInsets.zero,
        showSelectedIcon: false,
        style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(0, 48))),
        segments: const [
          ButtonSegment(value: 'en', label: Text('English')),
          ButtonSegment(value: 'fr', label: Text('Français')),
        ],
        selected: {ref.watch(appLanguageProvider)},
        onSelectionChanged: (choice) =>
            ref.read(appLanguageProvider.notifier).choose(choice.single),
      ),
    );
  }
}
