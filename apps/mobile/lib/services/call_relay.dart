import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../core/constants.dart';

/// The other person is waiting, so a slow relay is skipped.
const relayTimeout = Duration(seconds: 4);

/// Servers that help a call connect: a relay when there is one, which carries
/// calls that can't connect directly, as often happens on mobile data. Without
/// it, calls still work on most home networks. Never throws.
///
/// [ask] is what the server is asked with; tests replace it.
Future<List<Map<String, dynamic>>> getIceServers(
  String callId, {
  Future<Object?> Function(String callId) ask = _askServer,
}) async {
  try {
    final answer = await ask(callId).timeout(relayTimeout);
    final servers = [
      for (final server in (answer as Map)['iceServers'] as List)
        Map<String, dynamic>.from(server as Map),
    ];
    if (servers.isNotEmpty) return servers;
  } catch (e) {
    debugPrint('[WebRTC] calling without a relay → $e');
  }
  return stunServers;
}

Future<Object?> _askServer(String callId) async {
  final result = await FirebaseFunctions.instance
      .httpsCallable('getCallRelay', options: HttpsCallableOptions(timeout: relayTimeout))
      .call<Object?>({'callId': callId});
  return result.data;
}
