import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/attachments.dart';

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
}
