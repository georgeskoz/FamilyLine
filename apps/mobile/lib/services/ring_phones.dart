import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/constants.dart';

/// Asks the website's server to ring the other person's phones, which works
/// even if their app is closed. Never throws: an open app rings by itself.
///
/// Tries again if the network fails, as the server rings only once per call.
/// Resolves to what the server did, such as `sent` or `no-phone`, or null if it
/// never answered.
Future<String?> ringPhones(
  String callId, {
  Future<String?> Function() getToken = _signedInToken,
  http.Client? client,
  Duration retryDelay = const Duration(seconds: 2),
}) async {
  final http.Client connection = client ?? http.Client();
  try {
    final token = await getToken();
    if (token == null) return null;
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        final response = await connection
            .post(
              Uri.parse(ringPhonesUrl),
              headers: {
                'authorization': 'Bearer $token',
                'content-type': 'application/json',
              },
              body: jsonEncode({'callId': callId}),
            )
            .timeout(const Duration(seconds: 10));
        debugPrint('[Ring] ${response.statusCode} ${response.body}');
        if (response.statusCode != 500 && response.statusCode != 502) {
          return _outcomeOf(response.body) ?? 'http-${response.statusCode}';
        }
      } catch (e) {
        debugPrint('[Ring] attempt $attempt failed: $e');
      }
      if (attempt < 3) await Future<void>.delayed(retryDelay);
    }
  } catch (e) {
    debugPrint('[Ring] could not ring closed phones: $e');
  } finally {
    if (client == null) connection.close();
  }
  return null;
}

String? _outcomeOf(String body) {
  try {
    return (jsonDecode(body) as Map)['outcome'] as String?;
  } catch (_) {
    return null;
  }
}

Future<String?> _signedInToken() async =>
    FirebaseAuth.instance.currentUser?.getIdToken();
