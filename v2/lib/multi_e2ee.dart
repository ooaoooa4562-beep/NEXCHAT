import 'dart:convert';
import 'dart:io' show HttpClient;
import 'package:http/io_client.dart';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'secure_store.dart';
import 'package:http/http.dart' as http;
import 'e2ee.dart';

class DeviceAccessException implements Exception {
  const DeviceAccessException(this.status);
  final int status;
  @override String toString()=>'Ошибка доступа к устройству (HTTP $status)';
}

// The upstream ASGI keep-alive is five seconds. Retire idle sockets
// locally before then while still pooling bursts from the chat UI.
http.Client accountTransport()=>IOClient(HttpClient()..idleTimeout=const Duration(seconds:4));

class MultiE2ee {
 final NexE2ee core;
 final String base,token;
 MultiE2ee(this.core,this.base,this.token,{http.Client Function()? transport}):_factory=transport??accountTransport;
 static const storage=SecureStore();
 final _random=Random.secure();
 final _ed=Ed25519();
 final http.Client Function() _factory;
 late final http.Client _transport=_factory();
 final _fallback=<http.Client>{};
 bool _closed=false;
 void closeTransport(){
   _closed=true;
   _transport.close();
   for(final client in _fallback){client.close();}
 }
 Future<SimpleKeyPair>? _signing;
 Map<String,dynamic>? device;
 String get uid=>core.userId;
 Future<SimpleKeyPair> signing()=>_signing??=_loadSigning();
 Future<SimpleKeyPair> _loadSigning() async{
  final key='nexchat.sign.v2.$uid';
  final saved=await storage.read(key:key);
  if(saved!=null)return _ed.newKeyPairFromSeed(base64Decode(saved));
  final seed=List<int>.generate(32,(_)=>_random.nextInt(256));
  await storage.write(key:key,value:base64Encode(seed));
  return _ed.newKeyPairFromSeed(seed);
 }
 Future<String> hashText(String text) async=>(await Sha256().hash(utf8.encode(text))).bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
 Future<String> sign(List<dynamic> parts) async=>base64Encode((await _ed.sign(utf8.encode(jsonEncode(parts)),keyPair:await signing())).bytes);
 Future<dynamic> api(String path,{String method='GET',Map<String,dynamic>? body}) async{
  final uri=Uri.parse('$base$path');
  if(uri.scheme!='https')throw StateError('HTTPS required');
  final h={'Authorization':'Bearer $token','Content-Type':'application/json'};
  if(_closed)throw StateError('Transport closed');
  Future<http.Response> request(http.Client client)async{
    final req=http.Request(method,uri)..followRedirects=false..headers.addAll(h);
    if(body!=null)req.body=jsonEncode(body);
    return http.Response.fromStream(await client.send(req));
  }
  http.Response r;
  try{
    r=await request(_transport).timeout(const Duration(seconds:30));
  }on http.ClientException{
    // A stale pooled socket can die before headers. Never replay device mutations.
    // Both direct endpoints get-or-create under a transaction-scoped
    // pair lock. Repeat only the identical route, never downgrade secret.
    final direct=method=='POST'&&(path=='/chats'||path=='/chats/secret');
    if(_closed||method!='GET'&&!direct)rethrow;
    final fresh=_factory();
    _fallback.add(fresh);
    try{r=await request(fresh).timeout(const Duration(seconds:30));}
    finally{_fallback.remove(fresh);fresh.close();}
  }
  if(_closed)throw StateError('Transport closed');
  if(r.statusCode!=200)throw DeviceAccessException(r.statusCode);
  return jsonDecode(r.body);
 }
 Future<Map<String,dynamic>> openDirect(String name,{required bool secret})async{
   final response=await api(secret?'/chats/secret':'/chats',method:'POST',body:{'username':name,'secret':secret});
   final data=Map<String,dynamic>.from(response as Map);
   if(data['id'] is! String||data['secret']!=secret)throw StateError('Неверный тип чата');
   return data;
 }
 Future<Map<String,dynamic>>? _registering;
 Future<Map<String,dynamic>> register(String label)=>_registering??=_register(label).whenComplete(()=>_registering=null);
 Future<Map<String,dynamic>> _register(String label) async{
  final enc=await core.publicKey(await core.identity());
  final sig=base64Encode((await (await signing()).extractPublicKey()).bytes);
  final proof=await sign(['NEXCHAT/device/register/v2',await hashText(token),enc,sig]);
  final data=Map<String,dynamic>.from(await api('/e2ee/device',method:'PUT',body:{'encryption_key':enc,'signing_key':sig,'signature':proof,'label':label}) as Map);
  return device=data;
 }
 Future<List<Map<String,dynamic>>> devices() async=>(await api('/e2ee/devices') as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
 Future<String> deviceCode(Map<String,dynamic> d) async{
  if(d['id']==device?['id']){
   final ownEnc=await core.publicKey(await core.identity());
   final ownSig=base64Encode((await (await signing()).extractPublicKey()).bytes);
   if(d['encryption_key']!=ownEnc||d['signing_key']!=ownSig)throw StateError('Сервер вернул неверные ключи этого устройства');
  }
  return hashText(jsonEncode(['NEXCHAT/device/verify/v2',d['id'],d['encryption_key'],d['signing_key']]));
 }
 Future<void> action(Map<String,dynamic> target,String action) async{
  final actor=device;
  if(actor==null||actor['state']!='active')throw StateError('Устройство не подтверждено');
  final proof=await sign(['NEXCHAT/device/action/v2',await hashText(token),action,actor['id'],target['id'],target['encryption_key'],target['signing_key']]);
  await api('/e2ee/devices/${target['id']}/$action',method:'POST',body:{'signature':proof});
 }
 final _inFlight=<String,Future<List<Map<String,dynamic>>>>{};
 Future<List<Map<String,dynamic>>> roster(String chat)=>_inFlight.putIfAbsent(chat,
   ()=>_fetchRoster(chat).whenComplete((){_inFlight.remove(chat);}));
 Future<List<Map<String,dynamic>>> _fetchRoster(String chat) async{
  final rows=(await api('/chats/$chat/devices') as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
  final owners=rows.map((d)=>d['user_id']).toSet();
  final saved=rows.isNotEmpty&&rows.every((d)=>d['chat_saved']==true);
  if(saved){
    if(rows.length>5||owners.length!=1||!owners.contains(uid))throw StateError('Неверный состав устройств Избранного');
  }else if(rows.length<2||rows.length>10||owners.length!=2){
    throw StateError('Собеседник ещё не подключил устройство');
  }
  if(rows.map((d)=>d['id']).toSet().length!=rows.length)throw StateError('Повтор устройства');
  final mine=rows.singleWhere((d)=>d['id']==device?['id']);
  if(mine['user_id']!=uid||mine['encryption_key']!=await core.publicKey(await core.identity())||mine['signing_key']!=base64Encode((await (await signing()).extractPublicKey()).bytes))throw StateError('Подмена собственного ключа');
  for(final d in rows){for(final k in ['encryption_key','signing_key']){final v=d[k] as String;if(base64Decode(v).length!=32||base64Encode(base64Decode(v))!=v)throw StateError('Некорректный ключ');}}
  return rows..sort((a,b)=>(a['id'] as String).compareTo(b['id'] as String));
 }
 // Account-authenticated device enrollment: ordinary chats accept roster
 // additions/removals automatically, but never replace a known device key.
 // Secret chats still require explicit comparison on any roster change.
 final _negotiating = <String,Future<bool>>{};
 Future<bool> establish(String chat,List<Map<String,dynamic>> rows,{required bool secret}) async {
   final previous=_negotiating[chat]??Future.value(false);
   final operation=previous.then((_)=>_establish(chat,rows,secret),
     onError:(Object _,StackTrace __)=>_establish(chat,rows,secret));
   _negotiating[chat]=operation;
   try{return await operation;}finally{if(identical(_negotiating[chat],operation))_negotiating.remove(chat);}
 }
 Future<bool> _establish(String chat,List<Map<String,dynamic>> rows,bool secret) async {
   final pinned=await storage.read(key:pinKey(chat));
   final code=await fingerprint(chat,rows);
   if(pinned==code)return true;
   if(secret)return false;
   final past=await remembered(chat);
   final oldOwners=past.values.map((d)=>(d as Map)['user_id']).toSet();
   final newOwners=rows.map((d)=>d['user_id']).toSet();
   if(past.isNotEmpty&&(oldOwners.length!=newOwners.length||!oldOwners.containsAll(newOwners)))return false;
   // trust() rejects changes to previously recorded device identities/keys.
   await trust(chat,rows);
   return true;
 }
 Future<String> fingerprint(String chat,List<Map<String,dynamic>> rows)=>hashText(jsonEncode(['NEXCHAT/roster/v2',chat,for(final d in rows)[d['id'],d['user_id'],d['encryption_key'],d['signing_key']]]));
 String pinKey(String chat)=>'nexchat.roster.v2.$uid.$chat';
 Future<bool> trusted(String chat,List<Map<String,dynamic>> rows) async=>await storage.read(key:pinKey(chat))==await fingerprint(chat,rows);
 String historyKey(String chat)=>'${pinKey(chat)}.devices';
 Future<Map<String,dynamic>> remembered(String chat) async{
  final raw=await storage.read(key:historyKey(chat));
  return raw==null?<String,dynamic>{}:Map<String,dynamic>.from(jsonDecode(raw) as Map);
 }
 Future<void> trust(String chat,List<Map<String,dynamic>> rows) async{
  final past=await remembered(chat);
  for(final d in rows){
   final id=d['id'] as String;
   final old=past[id] as Map?;
   if(old!=null&&['user_id','encryption_key','signing_key'].any((k)=>old[k]!=d[k]))throw StateError('Ключ ранее известного устройства изменился');
   past[id]=d;
  }
  await storage.write(key:historyKey(chat),value:jsonEncode(past));
  await storage.write(key:pinKey(chat),value:await fingerprint(chat,rows));
 }
 String newId(){
  final b=List<int>.generate(16,(_)=>_random.nextInt(256));
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
 }
 String scope(String chat,String id,String sender,String recipient)=>jsonEncode(['NEXCHAT/device-box/v2',chat,id,sender,recipient]);
 Future<String> encrypt(String text,String chat,List<Map<String,dynamic>> rows,{String? messageId}) async{
  if(!await trusted(chat,rows))throw StateError('Состав устройств не подтверждён');
  final id=messageId??newId(),sender=device!['id'] as String;
  final pair=await core.identity();
  final boxes=<String,String>{};
  for(final d in rows){
   final recipient=d['id'] as String,context=scope(chat,id,sender,recipient);
   final key=await core.chatKey(pair,d['encryption_key'] as String,context);
   boxes[recipient]=await core.encrypt(text,key,context,uid);
  }
  final payload=jsonEncode({'id':id,'sender':sender,'boxes':boxes});
  return jsonEncode({'v':2,'payload':payload,'sig':await sign(['NEXCHAT/message/v2',chat,payload])});
 }
 Future<String> decrypt(String envelope,String chat,String senderUser,List<Map<String,dynamic>> rows) async{
  final open=await pageDecryptor(chat,rows);
  return open(envelope,senderUser);
 }
 Future<Future<String> Function(String,String)> pageDecryptor(String chat,List<Map<String,dynamic>> rows) async{
  if(!await trusted(chat,rows))throw StateError('Состав устройств не подтверждён');
  final past=await remembered(chat);
  final recipient=device!['id'] as String;
  return (String envelope,String senderUser) async {
  final outer=jsonDecode(envelope) as Map;
  if(outer['v']!=2)throw StateError('Предыдущая версия шифрования');
  final payload=outer['payload'] as String,p=jsonDecode(payload) as Map;
  final sender=p['sender'] as String,id=p['id'] as String;
  final d=past[sender] as Map?;
  if(d==null||d['user_id']!=senderUser)throw StateError('Неизвестный ключ отправителя');
  final ok=await _ed.verify(utf8.encode(jsonEncode(['NEXCHAT/message/v2',chat,payload])),signature:Signature(base64Decode(outer['sig'] as String),publicKey:SimplePublicKey(base64Decode(d['signing_key'] as String),type:KeyPairType.ed25519)));
  if(!ok)throw StateError('Подпись недействительна');
  final box=(p['boxes'] as Map)[recipient] as String?;
  if(box==null)throw StateError('Сообщение отправлено до подключения устройства');
  final context=scope(chat,id,sender,recipient);
  final key=await core.chatKey(await core.identity(),d['encryption_key'] as String,context);
  return core.decrypt(box,key,context,senderUser);
  };
 }
}
