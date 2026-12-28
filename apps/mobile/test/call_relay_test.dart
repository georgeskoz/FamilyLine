import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:familyline/core/constants.dart';
import 'package:familyline/services/call_relay.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses the relay the server gives for this call', () async {
    final servers = await getIceServers('c1', ask: (callId) async {
      expect(callId, 'c1');
      // The shape the plugin returns: untyped maps and lists.
      return <Object?, Object?>{
        'iceServers': <Object?>[
          <Object?, Object?>{
            'urls': <Object?>['turn:turn.cloudflare.com:3478?transport=udp'],
            'username': 'u',
            'credential': 'p',
          },
        ],
      };
    });
    expect(servers, [
      {
        'urls': ['turn:turn.cloudflare.com:3478?transport=udp'],
        'username': 'u',
        'credential': 'p',
      },
    ]);
  });

  test('calls without a relay when the server refuses or makes no sense', () async {
    expect(await getIceServers('c1', ask: (_) async => throw Exception('not deployed')),
        stunServers);
    expect(await getIceServers('c1', ask: (_) async => null), stunServers);
    expect(await getIceServers('c1', ask: (_) async => {'iceServers': <Object?>[]}), stunServers);
  });

  test('does not keep a call waiting for the relay', () {
    fakeAsync((async) {
      List<Map<String, dynamic>>? servers;
      getIceServers('c1', ask: (_) => Completer<Object?>().future).then((s) => servers = s);
      async.elapse(relayTimeout);
      expect(servers, stunServers);
    });
  });
}
