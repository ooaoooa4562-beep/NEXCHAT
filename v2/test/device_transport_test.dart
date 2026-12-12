import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexchat/e2ee.dart';
import 'package:nexchat/multi_e2ee.dart';

void main() {
  test(
      'Interrupted secret creation stays on the secret endpoint with identical body',
      () async {
    final writes = <String>[];
    final multi = MultiE2ee(NexE2ee('alice'), 'https://localhost', 'test',
        transport: () => MockClient((req) async {
              expect(req.url.path, '/chats/secret');
              expect(req.followRedirects, isFalse);
              writes.add(req.body);
              if (writes.length == 1) throw http.ClientException('dropped');
              return http.Response('{"id":"secret-id","secret":true}', 200);
            }));
    expect((await multi.openDirect('bob', secret: true))['id'], 'secret-id');
    expect(writes.length, 2);
    expect(writes.toSet().length, 1);
    multi.closeTransport();
  });
  test('Server cannot downgrade a private chat to ordinary on creation',
      () async {
    final multi = MultiE2ee(NexE2ee('alice'), 'https://localhost', 'test',
        transport: () => MockClient((req) async =>
            http.Response('{"id":"wrong","secret":false}', 200)));
    await expectLater(multi.openDirect('bob', secret: true), throwsStateError);
    multi.closeTransport();
  });

  test(
      'Concurrent device reads share a single recovery. No auth redirects or caching',
      () async {
    int requests = 0, clients = 0;
    final multi =
        MultiE2ee(NexE2ee('alice'), 'https://localhost', 'test', transport: () {
      clients++;
      return MockClient((r) async {
        expect(r.followRedirects, isFalse);
        if (++requests == 1) throw http.ClientException('connection closed');
        return http.Response('', 403);
      });
    });
    final a = multi.roster('one'), b = multi.roster('one');
    expect(identical(a, b), isTrue);
    await expectLater(a, throwsA(isA<DeviceAccessException>()));
    expect(clients, 2);
    expect(requests, 2);
    await expectLater(
        multi.roster('one'), throwsA(isA<DeviceAccessException>()));
    expect(requests, 3);
    multi.closeTransport();
    await expectLater(multi.devices(), throwsStateError);
  });
  test('device writes are never retried on transport errors', () async {
    int requests = 0;
    final multi = MultiE2ee(NexE2ee('alice'), 'https://localhost', 'test',
        transport: () => MockClient((r) async {
              requests++;
              throw http.ClientException('connection closed');
            }));
    for (final method in ['PUT', 'POST']) {
      await expectLater(multi.api('/e2ee/device', method: method, body: {}),
          throwsA(isA<http.ClientException>()));
    }
    expect(requests, 2);
    multi.closeTransport();
  });
}
