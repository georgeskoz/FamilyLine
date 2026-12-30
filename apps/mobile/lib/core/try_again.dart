import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

const tryAgainDelay = Duration(seconds: 5);

/// Firestore stops a listener for good after an error, which would leave this
/// phone deaf to calls and the doorbell until the app is restarted.
void tryAgainAfterError<T>(Ref<AsyncValue<T>> ref) {
  Timer? timer;
  ref.onDispose(() => timer?.cancel());
  // ignore: deprecated_member_use
  ref.listenSelf((_, next) {
    if (next.hasError && !next.isLoading) {
      timer?.cancel();
      timer = Timer(tryAgainDelay, ref.invalidateSelf);
    }
  });
}
