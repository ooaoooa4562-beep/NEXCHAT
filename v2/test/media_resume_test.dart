import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:nexchat/connection_manager.dart';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/attachments.dart';

import 'package:nexchat/media_queue.dart';
import 'package:nexchat/multi_e2ee.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'multi_e2ee_test.dart' show TestDevice, entry, makeDevice;

class _LocalDevice extends MultiE2ee {
  final TestDevice sender;
  final List<Map<String, dynamic>> rows;
  _LocalDevice(this.sender, String base, this.rows)
      : super(sender.core, base, 'local-test') {
    device = sender.device;
  }
  @override
  Future<SimpleKeyPair> signing() => sender.signing();
  @override
  Future<List<Map<String, dynamic>>> roster(String chat) async => rows;
}

void main() {
  test(
      'TLS media client retries the same encrypted part and resumes a broken download',
      () async {
    final temp = await Directory.systemTemp.createTemp('nex-media-qa');
    addTearDown(() => temp.delete(recursive: true));
    final cert = '${temp.path}/cert.pem', key = '${temp.path}/key.pem';
    final made = await Process.run('openssl', [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-days',
      '1',
      '-subj',
      '/CN=localhost',
      '-addext',
      'subjectAltName=IP:127.0.0.1',
      '-keyout',
      key,
      '-out',
      cert
    ]);
    expect(made.exitCode, 0);
    final tls = SecurityContext()
      ..useCertificateChain(cert)
      ..usePrivateKey(key);
    final server =
        await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, tls);
    final client =
        HttpClient(context: SecurityContext()..setTrustedCertificates(cert));
    addTearDown(() async {
      client.close(force: true);
      await server.close(force: true);
    });
    final target = Uri.parse('https://127.0.0.1:${server.port}/attachments');
    final clear = Uint8List.fromList(List.generate(580000, (i) => i % 251));
    final sealed = await PrivateAttachment.seal('a.bin', clear, 'chat');
    final uploads = <int>[], ranges = <String?>[], parts = <int, List<int>>{};
    server.listen((request) async {
      expect(request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer local-test');
      final response = request.response;
      if (request.method == 'PUT') {
        final offset = int.parse(request.uri.queryParameters['offset']!);
        uploads.add(offset);
        final part = await boundedRead(request, 524288);
        if (parts.containsKey(offset))
          expect(part, orderedEquals(parts[offset]!));
        parts[offset] = part;
        if (uploads.length == 1) {
          response.statusCode = 503;
        } else {
          final end = offset + part.length;
          response.write(jsonEncode({
            'offset': end,
            if (end == int.parse(request.uri.queryParameters['total']!))
              'id': 'm'
          }));
        }
      } else {
        final range = request.headers.value('range');
        ranges.add(range);
        final bytes = sealed.ciphertext;
        if (range == null) {
          // An interrupted body that ended between chunks.
          response.add(Uint8List.sublistView(bytes, 0, 8192));
        } else {
          response.statusCode = 206;
          response.headers.set('Content-Range',
              'bytes 8192-${bytes.length - 1}/${bytes.length}');
          response.add(Uint8List.sublistView(bytes, 8192));
        }
      }
      await response.close();
    });
    await uploadMedia(client, target, 'local-test', 'id', 'opaque',
        sealed.ciphertext, (_) {}, () => false, (_, __) {});
    expect(uploads, [0, 0, 524288]);
    final received = await downloadMedia(client, target, 'local-test',
        sealed.ciphertext.length, () => false, (_, __) {}, (_) {});
    expect(ranges, [null, 'bytes=8192-']);
    expect(await sealed.file.open(received, 'chat'), orderedEquals(clear));
  }, skip: !Platform.isLinux);
  for (final mode in ['account', 'compat', 'redirect', 'denied']) {
    test('Authenticated TLS socket: $mode', () async {
      final temp = await Directory.systemTemp.createTemp('nex-media-qa');
      addTearDown(() => temp.delete(recursive: true));
      final cert = '${temp.path}/cert.pem', key = '${temp.path}/key.pem';
      final made = await Process.run('openssl', [
        'req',
        '-x509',
        '-newkey',
        'rsa:2048',
        '-nodes',
        '-days',
        '1',
        '-subj',
        '/CN=localhost',
        '-addext',
        'subjectAltName=IP:127.0.0.1',
        '-keyout',
        key,
        '-out',
        cert
      ]);
      expect(made.exitCode, 0);
      final tls = SecurityContext()
        ..useCertificateChain(cert)
        ..usePrivateKey(key);
      final server =
          await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, tls);
      final paths = <String>[];
      final seen = Completer<void>();
      final cm =
          ConnectionManager('https://127.0.0.1:${server.port}', 'local-test');
      final sockets = <WebSocket>[];
      addTearDown(() async {
        cm.dispose();
        for (final socket in sockets) {
          await socket.close();
        }
        await server.close(force: true);
      });
      server.listen((request) async {
        paths.add(request.uri.path);
        if (mode == 'redirect') {
          await request.response.redirect(
              Uri.parse('https://127.0.0.1:${server.port}/redirected'));
          return;
        }
        if (mode == 'compat' && request.uri.path == '/ws/account') {
          request.response.statusCode = 403;
          await request.response.close();
          return;
        }
        final ws = await WebSocketTransformer.upgrade(request);
        sockets.add(ws);
        final compat = mode == 'compat';
        ws.listen((event) {
          final msg = jsonDecode(event as String);
          if (msg['token'] != null) {
            expect(msg['token'], 'local-test');
            expect(msg['sync'], compat ? 2 : 3);
            if (!compat) ws.add(jsonEncode({'type': 'ready', 'typing': true}));
          }
          if (compat || msg['op'] == 'subscribe') {
            ws.add(jsonEncode(mode == 'denied'
                ? {'type': 'error', 'status': 403, 'subscription': msg['id']}
                : {
                    'type': 'window',
                    'keys': 'pin',
                    'ids': [],
                    'upserts': [],
                    if (!compat) ...{'chat': 'c', 'subscription': msg['id']}
                  }));
          }
        });
      });
      final context = SecurityContext()..setTrustedCertificates(cert);
      // Construct the trusted client outside the override to avoid recursion.
      final zone = Zone.current;
      await HttpOverrides.runZoned(() async {
        final sub = cm.subscribe('c', (frame) {
          expect(mode, anyOf('account', 'compat'));
          expect(frame['keys'], 'pin');
          seen.complete();
        }, () {
          expect(mode, anyOf('denied', 'redirect'));
          seen.complete();
        });
        await seen.future.timeout(const Duration(seconds: 5));
        sub.close();
      }, createHttpClient: (_) => zone.run(() => HttpClient(context: context)));
      expect(paths, ['/ws/account', if (mode == 'compat') '/ws/chats/c']);
    }, skip: !Platform.isLinux);
  }
  test('Queue restart continues the same signed media ID and peer can decrypt',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('nex-media-qa');
    addTearDown(() => temp.delete(recursive: true));
    final cert = '${temp.path}/cert.pem', key = '${temp.path}/key.pem';
    final made = await Process.run('openssl', [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-days',
      '1',
      '-subj',
      '/CN=localhost',
      '-addext',
      'subjectAltName=IP:127.0.0.1',
      '-keyout',
      key,
      '-out',
      cert
    ]);
    expect(made.exitCode, 0);
    final tls = SecurityContext()
      ..useCertificateChain(cert)
      ..usePrivateKey(key);
    final server =
        await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, tls);
    addTearDown(() => server.close(force: true));
    final base = 'https://127.0.0.1:${server.port}';
    final sender = await makeDevice('alice', 'a1'),
        receiver = await makeDevice('bob', 'b1');
    final rows = [await entry(sender), await entry(receiver)];
    final multi = _LocalDevice(sender, base, rows);
    await multi.trust('chat', rows);
    await receiver.trust('chat', rows);
    final cm = ConnectionManager(base, 'local-test');
    addTearDown(cm.dispose);
    final ids = <String>{},
        offsets = <int>[],
        packet = BytesBuilder(copy: false);
    server.listen((r) async {
      final offset = int.parse(r.uri.queryParameters['offset']!);
      offsets.add(offset);
      ids.add(r.uri.pathSegments.last);
      final bytes = await boundedRead(r, 524288);
      packet.add(bytes);
      final end = offset + bytes.length;
      r.response.write(jsonEncode({
        'offset': end,
        if (end == int.parse(r.uri.queryParameters['total']!)) 'id': 'committed'
      }));
      await r.response.close();
    });
    MediaQueue create() => MediaQueue(multi, cm,
        directory: temp,
        makeClient: () => HttpClient(
            context: SecurityContext()..setTrustedCertificates(cert)));
    final first = create();
    final pause = Completer<void>();
    first.addListener(() {
      if ((first.progress('chat') ?? 0) > 0 && !pause.isCompleted) {
        first.pause(true);
        pause.complete();
      }
    });
    final clear = Uint8List.fromList(List.generate(750000, (n) => n % 253));
    await first.enqueue('chat', 'voice.m4a', clear);
    await pause.future.timeout(const Duration(seconds: 10));
    first.dispose();
    expect(offsets, [0]);
    final second = create(), done = Completer<void>();
    addTearDown(second.dispose);
    second.addListener(() {
      if (second.failed('chat')) fail('Failed to resume upload');
      if (!second.has('chat') && !done.isCompleted) done.complete();
    });
    await second.start();
    await done.future.timeout(const Duration(seconds: 10));
    expect(offsets, [0, 524288]);
    expect(ids.length, 1);
    final all = packet.takeBytes();
    final split = 4 + ByteData.sublistView(all).getUint32(0);
    final envelope = utf8.decode(Uint8List.sublistView(all, 4, split));
    expect(envelope, isNot(contains('voice.m4a')));
    final file = PrivateAttachment.parse(
        await receiver.decrypt(envelope, 'chat', 'alice', rows));
    expect(file.name, 'voice.m4a');
    expect(await file.open(Uint8List.sublistView(all, split), 'chat'),
        orderedEquals(clear));
    final third = create();
    await third.start();
    expect(third.has('chat'), isFalse);
    third.dispose();
  }, skip: !Platform.isLinux);
}
