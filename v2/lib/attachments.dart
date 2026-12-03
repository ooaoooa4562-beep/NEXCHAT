import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

const maxAttachmentBytes = 8 * 1024 * 1024;
final _aes = AesGcm.with256bits();

String attachmentName(String original) {
  var name = original.split(RegExp(r'[/\\]')).last
      .replaceAll(RegExp(r'[\x00-\x1f<>:"|?*\u007f\u202a-\u202e\u2066-\u2069]'), '_')
      .trim().replaceAll(RegExp(r'[. ]+$'), '');
  if (name.length > 100) name = String.fromCharCodes(name.runes.take(90));
  if (name.isEmpty || RegExp(r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)', caseSensitive:false).hasMatch(name)) {
    return 'attachment';
  }
  return name;
}

class PrivateAttachment {
  const PrivateAttachment(this.name, this.size, this.key);
  final String name;
  final int size;
  final SecretKey key;

  static Future<({PrivateAttachment file, Uint8List ciphertext})> seal(
      String name, Uint8List bytes, String chat) async {
    if (bytes.isEmpty || bytes.length > maxAttachmentBytes) throw const FormatException('Размер файла от 1 байта до 8 МиБ');
    final key = await _aes.newSecretKey();
    final box = await _aes.encrypt(bytes, secretKey: key, aad: _context(chat));
    return (file: PrivateAttachment(attachmentName(name), bytes.length, key), ciphertext: box.concatenation());
  }

  static List<int> _context(String chat) => utf8.encode('NEXCHAT/attachment/v1/$chat');
  Future<String> descriptor() async => jsonEncode({
    'type':'nexchat.file.v1', 'name':name, 'size':size, 'key':base64Encode(await key.extractBytes()),
  });

  factory PrivateAttachment.parse(String descriptor) {
    final data = jsonDecode(descriptor);
    if (data is! Map || data['type'] != 'nexchat.file.v1' || data['name'] is! String ||
        data['size'] is! int || data['size'] < 1 || data['size'] > maxAttachmentBytes) {
      throw const FormatException('Некорректное вложение');
    }
    final bytes = base64Decode(data['key'] as String);
    if (bytes.length != 32) throw const FormatException('Некорректный ключ файла');
    return PrivateAttachment(attachmentName(data['name'] as String), data['size'] as int, SecretKey(bytes));
  }

  Future<Uint8List> open(Uint8List bytes, String chat) async {
    if (bytes.length != size + 28) throw const FormatException('Неверный размер файла');
    final box = SecretBox.fromConcatenation(bytes, nonceLength:12, macLength:16);
    return Uint8List.fromList(await _aes.decrypt(box, secretKey:key, aad:_context(chat)));
  }
}

Future<void> uploadEncryptedFile(HttpClient client, Uri uri, String token, String envelope,
    Uint8List ciphertext, void Function(double) onProgress) async {
  if (uri.scheme != 'https') throw StateError('Требуется HTTPS');
  final header = utf8.encode(envelope);
  if (header.length > 48000) throw const FormatException('Слишком большой конверт');
  final length = ByteData(4)..setUint32(0,header.length);
  final request = await client.postUrl(uri);
  request.followRedirects = false;
  request.headers.set(HttpHeaders.authorizationHeader,'Bearer $token');
  request.headers.contentType = ContentType.binary;
  request.contentLength = 4 + header.length + ciphertext.length;
  request.add(length.buffer.asUint8List());
  request.add(header);
  const chunk = 64 * 1024;
  for (int offset = 0; offset < ciphertext.length; offset += chunk) {
    final end = (offset + chunk).clamp(0,ciphertext.length);
    request.add(Uint8List.sublistView(ciphertext,offset,end));
    await request.flush();
    onProgress(end / ciphertext.length);
  }
  final response = await request.close();
  await response.drain<void>();
  if (response.statusCode != 201) throw HttpException('Загрузка файла: HTTP ${response.statusCode}');
}

Future<Uint8List> boundedRead(Stream<List<int>> source, int limit) async {
  final result = BytesBuilder(copy:false);
  await for (final bytes in source) {
    if (result.length + bytes.length > limit) throw const FormatException('Файл превышает лимит');
    result.add(bytes);
  }
  return result.takeBytes();
}
