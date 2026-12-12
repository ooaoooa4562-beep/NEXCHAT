import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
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
    if(bytes.length>=256*1024)return Isolate.run(()=>_seal(name,bytes,chat));
    return _seal(name,bytes,chat);
  }
  static Future<({PrivateAttachment file, Uint8List ciphertext})> _seal(
      String name, Uint8List bytes, String chat) async{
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
    if(bytes.length>=256*1024)return Isolate.run(()=>_open(bytes,chat));
    return _open(bytes,chat);
  }
  Future<Uint8List> _open(Uint8List bytes,String chat)async{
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

/// Keep the same signed envelope and ciphertext across all retries.
Future<void> uploadMedia(HttpClient client, Uri uri, String token, String id,
    String envelope, Uint8List ciphertext, void Function(double) progress,
    bool Function() cancelled, void Function(int, Duration) sample,{int startOffset=0,Future<void> Function(int)? checkpoint}) async {
  if (uri.scheme != 'https') throw StateError('Требуется HTTPS');
  final header = utf8.encode(envelope);
  if (header.length > 48000) throw const FormatException('Слишком большой конверт');
  final prefix = ByteData(4)..setUint32(0,header.length);
  final meta=Uint8List(4+header.length)..setRange(0,4,prefix.buffer.asUint8List())..setRange(4,4+header.length,header);
  final total=meta.length+ciphertext.length;
  if(startOffset<0||startOffset>=total||startOffset%(512*1024)!=0)throw const FormatException('Invalid resume offset');
  var offset=startOffset, failures=0, restarts=0;
  while(offset<total && !cancelled()){
    final end=(offset+512*1024).clamp(0,total);
    final clock=Stopwatch()..start();
    final target=uri.replace(path:'${uri.path}/$id',queryParameters:{'offset':'$offset','total':'${total}'});
    try {
      final request=await client.putUrl(target).timeout(const Duration(seconds:20));
      request.followRedirects=false;
      request.headers.set(HttpHeaders.authorizationHeader,'Bearer $token');
      request.headers.contentType=ContentType.binary;
      request.contentLength=end-offset;
      if(offset==0)request.add(meta);
      request.add(Uint8List.sublistView(ciphertext,offset==0?0:offset-meta.length,end-meta.length));
      final response=await request.close().timeout(const Duration(seconds:40));
      final bytes=await boundedRead(response.timeout(const Duration(seconds:10)),4096);
      if(response.statusCode==404 && offset==0){
        await uploadEncryptedFile(client,uri,token,envelope,ciphertext,progress);
        sample(total,clock.elapsed);return;
      }
      if(response.statusCode==410 && offset>0 && restarts++<2){offset=0;continue;}
      if(response.statusCode==408||response.statusCode==429||response.statusCode>=500)throw const SocketException('Повтор передачи');
      if(response.statusCode!=200)throw StateError('Загрузка: HTTP ${response.statusCode}');
      final result=jsonDecode(utf8.decode(bytes));
      if(result is! Map||result['offset'] is! int)throw const FormatException();
      final next=result['offset'] as int;
      if(next<end||next>total||(next<total&&next%(512*1024)!=0)||(next==total&&result['id'] is! String))throw const FormatException();
      sample(end-offset,clock.elapsed);offset=next;failures=0;
      if(offset<total)await checkpoint?.call(offset);
      progress(offset/total);
      continue;
    } on IOException {if(cancelled()||++failures>4)rethrow;}
      on TimeoutException {if(cancelled()||++failures>4)rethrow;}
    await Future<void>.delayed(Duration(seconds:1<<failures));
  }
  if(cancelled())throw const HttpException('Передача остановлена');
}

Future<Uint8List> downloadMedia(HttpClient client,Uri uri,String token,int size,
    bool Function() cancelled,void Function(int,Duration) sample,void Function(double) progress) async {
  if(uri.scheme!='https'||size<1||size>maxAttachmentBytes+28)throw const FormatException();
  final buffer=Uint8List(size);
  var offset=0;
  for(var attempt=0;attempt<5&&!cancelled();attempt++){
    try{
      final request=await client.getUrl(uri).timeout(const Duration(seconds:20));
      request.followRedirects=false;
      request.headers.set(HttpHeaders.authorizationHeader,'Bearer $token');
      if(offset>0)request.headers.set('Range','bytes=$offset-');
      final clock=Stopwatch()..start();
      final response=await request.close().timeout(const Duration(seconds:30));
      if(response.statusCode==200){offset=0;}
      else if(response.statusCode==206 && response.headers.value('Content-Range')=='bytes $offset-${size-1}/$size'){}
      else if(response.statusCode>=500){await response.drain<void>().timeout(const Duration(seconds:15));throw const SocketException('Сервер недоступен');}
      else{throw StateError('Файл недоступен');}
      final start=offset;
      try{
        await for(final block in response.timeout(const Duration(seconds:30))){
          if(cancelled()||offset+block.length>size)throw const FormatException();
          buffer.setRange(offset,offset+block.length,block);offset+=block.length;
          progress(offset/size);
        }
      }finally{if(offset>start)sample(offset-start,clock.elapsed);}
      if(offset==size)return buffer;
    }on IOException{if(attempt==4)rethrow;}
     on TimeoutException{if(attempt==4)rethrow;}
    if(offset==size)return buffer;
    if(!cancelled())await Future<void>.delayed(Duration(seconds:1<<attempt));
  }
  throw const HttpException('Загрузка прервана');
}
