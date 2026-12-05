import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'multi_e2ee.dart';
import 'secure_store.dart';

typedef ChatRow = Map<String,dynamic>;

/// A single writer per authenticated account. The exact signed envelope is
/// committed before POST, so a lost response can be retried byte-for-byte.
class ChatOutbox extends ChangeNotifier {
  ChatOutbox(this.multi,{http.Client? transport}):client=transport??http.Client();
  final http.Client client;
  final MultiE2ee multi;
  static const store = SecureStore();
  static Future<void> _writes = Future.value();
  String get _key => 'nexchat.outbox.v1.${multi.uid}';
  List<ChatRow> items = [];
  final acknowledgements = StreamController<ChatRow>.broadcast();
  bool stopped=false, draining=false;
  Timer? retry;
  int failures=0;
  Future<void> change(void Function(List<ChatRow>) mutate) {
    final task = _writes.then((_) async {
      final raw=await store.read(key:_key);
      final next=raw==null?<ChatRow>[]:(jsonDecode(raw) as List).cast<ChatRow>();
      mutate(next);
      if(next.isEmpty){await store.delete(key:_key);}else{await store.write(key:_key,value:jsonEncode(next));}
      items=next;
      if(!stopped)notifyListeners();
    });
    _writes=task.catchError((Object _){});
    return task;
  }
  Future<void> start() async {
    await _writes;
    final raw=await store.read(key:_key);
    if(stopped)return;
    if(raw!=null)items=(jsonDecode(raw) as List).cast<ChatRow>();
    notifyListeners();
    wake();
  }
  Future<void> enqueue(String chat,String text,String id,String pin) async {
    await change((rows){
      if(rows.length>=60)throw StateError('Очередь заполнена');
      rows.add({'id':id,'chat':chat,'body':text,'pin':pin,'created_at':DateTime.now().toUtc().toIso8601String()});
    });
    wake();
  }
  Future<void> update(String id,ChatRow fields)=>change((rows){
    for(final row in rows){if(row['id']==id)row.addAll(fields);}
  });
  void wake(){
    if(stopped||draining||items.every((r)=>r['error']!=null))return;
    retry?.cancel();unawaited(_drain());
  }
  Future<void> _drain()async{
    draining=true;
    final rosters=<String,List<ChatRow>>{};
    try{
      while(!stopped){
        final item=items.where((r)=>r['error']==null).firstOrNull;
        if(item==null)break;
        final id=item['id'] as String,chat=item['chat'] as String;
        var envelope=item['envelope'] as String?;
        if(envelope==null){
          if(multi.device?['state']!='active')await multi.register('NEXCHAT');
          final rows=rosters[chat]??=await multi.roster(chat);
          if(item['pin']!=await multi.fingerprint(chat,rows)||!await multi.trusted(chat,rows)){
            await update(id,{'error':'Изменились ключи. Проверьте устройства.'});continue;
          }
          envelope=await multi.encrypt(item['body'] as String,chat,rows,messageId:id);
          if(stopped)break;
          await update(id,{'envelope':envelope});
        }
        if(stopped)break;
        final uri=Uri.parse('${multi.base}/chats/$chat/messages');
        if(uri.scheme!='https')throw StateError('Требуется HTTPS');
        final response=await client.post(uri,headers:{'Authorization':'Bearer ${multi.token}','Content-Type':'application/json'},
            body:jsonEncode({'body':envelope,'retry_id':id})).timeout(const Duration(seconds:20));
        if(stopped)break;
        if(response.statusCode==201){
          final serverId=(jsonDecode(response.body) as Map)['id'] as String;
          acknowledgements.add({...item,'server_id':serverId});
          await change((rows)=>rows.removeWhere((r)=>r['id']==id));
          failures=0;
        }else if([400,401,403,404,409,413,422].contains(response.statusCode)){
          await update(id,{'error':response.statusCode==409?'Проверьте состав устройств':'Сервер отклонил сообщение (HTTP ${response.statusCode})'});
        }else{throw StateError('Повторить позже');}
      }
    }catch(_){failures=(failures+1).clamp(1,5);}
    finally{
      draining=false;
      if(!stopped&&items.any((r)=>r['error']==null))retry=Timer(Duration(seconds:1<<failures),wake);
    }
  }
  Future<void> retryItem(String id,String pin) async{
    await change((rows){
      for(final row in rows.where((r)=>r['id']==id)){
        if(row['pin']!=pin){row.remove('envelope');row['pin']=pin;}
        row.remove('error');
      }
    });
    wake();
  }
  @override void dispose(){stopped=true;client.close();retry?.cancel();acknowledgements.close();super.dispose();}
}

class ChatCache {
  ChatCache(String uid,String chat):key='nexchat.history.cache.v1.$uid.$chat';
  final String key;
  static const store=SecureStore();
  Future<List<ChatRow>> load(String pin) async{
    final raw=await store.read(key:key);
    if(raw==null)return [];
    final data=jsonDecode(raw) as Map;
    if(data['pin']!=pin)return [];
    return (data['rows'] as List).cast<ChatRow>();
  }
  Future<void> save(String pin,List<ChatRow> rows) async{
    // Only verified, non-expiring text can be displayed offline. Older servers
    // omit expiry metadata and are deliberately excluded from the disk cache.
    final recent=rows.reversed.take(24).where((r)=>r['verified']==true && r['file']==null &&
      r.containsKey('expires_at') && r['expires_at']==null).toList().reversed.toList();
    await store.write(key:key,value:jsonEncode({'pin':pin,'rows':recent}));
  }
}
