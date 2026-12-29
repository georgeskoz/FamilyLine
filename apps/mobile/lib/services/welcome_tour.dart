import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'auth_service.dart';

/// Whether this phone has shown the welcome tour, read before the app starts.
final tourSeenAtStartProvider = Provider<bool>((_) => true);

final welcomeTourProvider = NotifierProvider<WelcomeTour, bool>(WelcomeTour.new);

/// True once the tour has been seen or someone has signed in on this phone, so
/// it only greets new people. Kept on the phone because it comes before any
/// account.
class WelcomeTour extends Notifier<bool> {
  static Future<File> _mark() async =>
      File('${(await getApplicationSupportDirectory()).path}/welcome_tour_seen');

  static Future<bool> seen() async {
    try {
      return await (await _mark()).exists().timeout(const Duration(seconds: 2));
    } catch (_) {
      return false;
    }
  }

  @override
  bool build() {
    ref.listen(authStateProvider, (_, next) {
      if (next.valueOrNull != null) unawaited(finish());
    });
    return ref.watch(tourSeenAtStartProvider);
  }

  Future<void> finish() async {
    if (state) return;
    state = true;
    try {
      await (await _mark()).create(recursive: true);
    } catch (e) {
      // ignore: avoid_print
      print('[WelcomeTour] could not remember it was seen: $e');
    }
  }
}
