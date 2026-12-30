import 'package:familyline/services/ring_phones.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Future<List<http.Request>> ring(
    Future<http.Response> Function(int attempt) reply, {
    String? token = 'me',
  }) async {
    final requests = <http.Request>[];
    await ringPhones(
      'call-1',
      getToken: () async => token,
      retryDelay: Duration.zero,
      client: MockClient((request) {
        requests.add(request);
        return reply(requests.length);
      }),
    );
    return requests;
  }

  test('asks the server to ring for this call', () async {
    final requests = await ring((_) async => http.Response('{}', 200));
    expect(requests.single.url.toString(), 'https://www.familylineapp.com/api/calls/ring');
    expect(requests.single.headers['authorization'], 'Bearer me');
    expect(requests.single.body, '{"callId":"call-1"}');
  });

  test('tries again when the network fails, and never throws', () async {
    final recovered = await ring((attempt) async =>
        attempt == 1 ? throw http.ClientException('offline') : http.Response('{}', 200));
    expect(recovered, hasLength(2));
    expect(await ring((_) async => throw http.ClientException('offline')), hasLength(3));
  });

  test('says what the server did', () async {
    Future<String?> outcome(http.Response reply) => ringPhones('call-1',
        getToken: () async => 'me',
        retryDelay: Duration.zero,
        client: MockClient((_) async => reply));
    expect(await outcome(http.Response('{"outcome":"no-phone"}', 200)), 'no-phone');
    expect(await outcome(http.Response('oops', 404)), 'http-404');
    expect(await outcome(http.Response('oops', 500)), isNull);
  });

  test('does not repeat a refusal, or ask when signed out', () async {
    expect(await ring((_) async => http.Response('{}', 404)), hasLength(1));
    expect(await ring((_) async => http.Response('{}', 503)), hasLength(1));
    expect(await ring((_) async => http.Response('{}', 200), token: null), isEmpty);
  });
}
