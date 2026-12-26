import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/auth_service.dart';

// Joined into text first, because the profile changes often and two equal sets
// would otherwise count as a change and reload everything that is filtered.
final _blockedKeyProvider = Provider<String>((ref) {
  final profile = ref.watch(currentUserProfileProvider).valueOrNull;
  return (profile?.blockedPeople.keys.toList()?..sort())?.join('\n') ?? '';
});

final _hiddenKeyProvider = Provider<String>((ref) {
  final profile = ref.watch(currentUserProfileProvider).valueOrNull;
  return (profile?.hiddenContent.toList()?..sort())?.join('\n') ?? '';
});

Set<String> _split(String key) => key.isEmpty ? const {} : key.split('\n').toSet();

/// People the signed-in person blocked.
final blockedUidsProvider =
    Provider<Set<String>>((ref) => _split(ref.watch(_blockedKeyProvider)));

/// Things the signed-in person reported and no longer sees.
final hiddenContentProvider =
    Provider<Set<String>>((ref) => _split(ref.watch(_hiddenKeyProvider)));
