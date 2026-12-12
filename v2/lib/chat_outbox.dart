import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'multi_e2ee.dart';
import 'media_queue.dart';
import 'connection_manager.dart';
import 'outbox_journal.dart';
import 'secure_store.dart';

typedef ChatRow = Map<String,dynamic>;

/// A single writer per authenticated account. The exact signed envelope is
/// committed before POST, so a lost response can be retried byte-for-byte.
class ChatOutbox extends ChangeNotifier {
  ChatOutbox(this.multi,{http.Client? transport,this.directory}):client=transport??accountTransport();
  final http.Client client;
  final MultiE2ee multi;
  late final connections = ConnectionManager(multi.base, multi.token);
  late final media=MediaQueue(multi,connections,directory:directory);
  final _historyMemory = <String, ChatCache>{};
  int _historyEpoch = 0;
  bool _warmingHistory = false;

  ChatCache historyCache(String chat) {
    final existing = _historyMemory.remove(chat);
    final entry = existing ?? ChatCache(multi.uid, chat, memory: true);
    _historyMemory[chat] = entry;
    while (_historyMemory.length > 8) {
      _historyMemory.remove(_historyMemory.keys.first)?.forgetMemory();
    }
    return entry;
  }

  ChatRow? lastPreview(String chat)=>_historyMemory[chat]?._preview?.rows.lastOrNull;

  void clearHistoryMemory() {
    _historyEpoch++;
    for (final cache in _historyMemory.values) {
      cache.forgetMemory();
    }
    _historyMemory.clear();
  }

  /// Warm only a few ordinary chats, and only data already cached securely.
  Future<void> warmHistory(List<dynamic> chats) async {
    if (stopped || _warmingHistory) return;
    _warmingHistory = true;
    final epoch = _historyEpoch;
    try {
      for (final chat in chats.where((c) => c['secret'] != true).take(3)) {
        if (stopped || epoch != _historyEpoch) break;
        final id = chat['id'].toString();
        final pin = await MultiE2ee.storage.read(key: multi.pinKey(id));
        if (stopped || epoch != _historyEpoch) break;
        if (pin != null) await historyCache(id).load(pin);
      }
    } catch (_) {
      // A cache miss must never prevent the normal network path.
    } finally {
      _warmingHistory = false;
    }
  }
  final Directory? directory;
  late OutboxJournal journal;
  Future<void>? _ready;
  final _recent=<String,({List<ChatRow> rows,DateTime time})>{};
  void rememberRoster(String chat,List<ChatRow> rows) {
    if(_recent.length>=8)_recent.remove(_recent.keys.first);
    _recent[chat]=(rows:rows,time:DateTime.now());
  }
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
      await _initialize();
      final previous={for(final item in items)item['id']:item};
      final next=items.map((r)=>ChatRow.from(r)).toList();
      mutate(next);
      final ids=next.map((r)=>r['id']).toSet();
      await journal.commit(next.where((r)=>!mapEquals(previous[r['id']],r)).toList(),
          previous.keys.where((id)=>!ids.contains(id)).cast<String>().toList());
      items=next;
      if(!stopped)notifyListeners();
    });
    _writes=task.catchError((Object _){});
    return task;
  }
  Future<void> _initialize()=>_ready??=_open().catchError((Object e){_ready=null;throw e;});
  Future<void> _open()async{
    journal=await OutboxJournal.open(multi.core,directory:directory);
    items=await journal.load();
    final legacy=await store.read(key:_key);
    if(legacy!=null){
      final ids=items.map((r)=>r['id']).toSet();
      final missing=(jsonDecode(legacy) as List).cast<ChatRow>().where((r)=>ids.add(r['id'])).toList();
      await journal.commit(missing,[]);
      items.addAll(missing);
      await store.delete(key:_key);
    }
  }
  Future<void> start() async {
    await _writes;
    await _initialize();
    if(stopped)return;
    notifyListeners();
    wake();
  }
  Future<void> enqueue(String chat,String text,String id,String pin,{DateTime? composedAt}) async {
    await change((rows){
      if(rows.length>=60)throw StateError('Очередь заполнена');
      rows.add({'id':id,'chat':chat,'body':text,'pin':pin,'created_at':(composedAt??DateTime.now()).toUtc().toIso8601String()});
    });
    wake();
  }
  Future<void> update(String id,ChatRow fields)=>change((rows){
    for(final row in rows){if(row['id']==id)row.addAll(fields);}
  });
  bool paused=false;
  void pauseTransfers(bool value){if(paused==value)return;paused=value;if(value){retry?.cancel();}else{wake();}}
  void wake(){
    if(stopped||paused||draining||items.every((r)=>r['error']!=null))return;
    retry?.cancel();unawaited(_drain());
  }
  Future<void> _drain()async{
    draining=true;
    final rosters=<String,List<ChatRow>>{};
    try{
      while(!stopped&&!paused){
        final item=items.where((r)=>r['error']==null).firstOrNull;
        if(item==null)break;
        final id=item['id'] as String,chat=item['chat'] as String;
        var envelope=item['envelope'] as String?;
        if(envelope==null){
          if(multi.device?['state']!='active')await multi.register('NEXCHAT');
          final known=_recent[chat];
          final rows=rosters[chat]??=(known!=null&&DateTime.now().difference(known.time)<const Duration(seconds:30))?known.rows:await multi.roster(chat);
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
      if(!stopped&&!paused&&items.any((r)=>r['error']==null))retry=Timer(Duration(seconds:1<<failures),wake);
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
  @override void dispose(){stopped=true;media.dispose();connections.dispose();clearHistoryMemory();multi.closeTransport();client.close();retry?.cancel();acknowledgements.close();super.dispose();}
}

class ChatCache {
  ChatCache(this.uid,this.chat,{bool memory=false}):_memoryEnabled=memory;
  final String uid,chat;
  bool _memoryEnabled;
  String? _memoryRaw;
  String? _persistedRaw;
  ({String pin,List<ChatRow> rows})? _preview;
  ({String pin,Map<String,ChatRow> wire,Map<String,ChatRow> decoded,Map<String,String> versions})? _window;
  void forgetMemory(){_memoryEnabled=false;_memoryRaw=null;_persistedRaw=null;_preview=null;_window=null;}
  ({String pin,List<ChatRow> rows})? peek(){
    final p=_preview;
    return p==null?null:(pin:p.pin,rows:p.rows.map((r)=>ChatRow.of(r)).toList());
  }

  // Only authenticated, non-expiring text messages. Attachment keys,
  // secret chat windows, and unverified rows must not be retained here.
  void rememberWindow(String pin,Map<String,ChatRow> wire,
      Map<String,ChatRow> decoded,Map<String,String> versions){
    if(!_memoryEnabled)return;
    final w=<String,ChatRow>{},d=<String,ChatRow>{},v=<String,String>{};
    var budget=128*1024;
    for(final id in versions.keys.toList().reversed.take(40)){
      final row=decoded[id],cipher=wire[id],version=versions[id];
      if(row==null||cipher==null||version==null||row['verified']!=true||
          row['file']!=null||cipher['has_attachment']==true||
          !row.containsKey('expires_at')||row['expires_at']!=null)continue;
      final size=(cipher['body']?.toString().length??0)+(row['body']?.toString().length??0);
      if(size>budget)continue;
      budget-=size;w[id]=ChatRow.of(cipher);d[id]=ChatRow.of(row);v[id]=version;
    }
    _window=(pin:pin,wire:w,decoded:d,versions:v);
  }
  ({Map<String,ChatRow> wire,Map<String,ChatRow> decoded,Map<String,String> versions})? resume(String pin){
    final w=_window;
    if(w==null||w.pin!=pin||w.versions.isEmpty)return null;
    return (wire:w.wire.map((k,v)=>MapEntry(k,ChatRow.of(v))),decoded:w.decoded.map((k,v)=>MapEntry(k,ChatRow.of(v))),versions:Map.of(w.versions));
  }
  void clearWindow(){_window=null;}
  String get key=>'nexchat.history.cache.v1.$uid.$chat';
  static const store=SecureStore();
  static Future<void> _writes=Future.value();
  static Future<void> serialize(Future<void> Function() body){
    final task=_writes.then((_)=>body());_writes=task.catchError((Object _){});return task;
  }
  static String _index(String uid)=>'nexchat.history.recent.v1.$uid';
  static Future<void> clearAccount(String uid)=>serialize(()async{
    await store.deletePrefix('nexchat.history.cache.v1.$uid.');
    await store.delete(key:_index(uid));
  });
  Future<List<ChatRow>> load(String pin) async{
    final preview=peek();
    if(preview!=null)return preview.pin==pin?preview.rows:[];
    var raw=_memoryRaw;
    if(raw==null){
      await _writes;
      final disk=await store.read(key:key);
      if(_memoryEnabled){
        if(_memoryRaw==null){_memoryRaw=disk??'';_persistedRaw=_memoryRaw;}
        raw=_memoryRaw;
      }else{
        raw=disk;
      }
    }
    if(raw==null||raw.isEmpty)return [];
    final data=jsonDecode(raw) as Map;
    if(data['pin']!=pin)return [];
    final rows=(data['rows'] as List).cast<ChatRow>();
    if(_memoryEnabled)_preview=(pin:pin,rows:rows.map((r)=>ChatRow.of(r)).toList());
    return rows;
  }
  Future<void> save(String pin,List<ChatRow> rows) {
    final recent=rows.reversed.take(40).where((r)=>r['verified']==true && r['file']==null &&
      r.containsKey('expires_at') && r['expires_at']==null).toList().reversed.toList();
    final encoded=recent.isEmpty?'':jsonEncode({'pin':pin,'rows':recent});
    if(_memoryEnabled){
      _memoryRaw=encoded;
      _preview=recent.isEmpty?null:(pin:pin,rows:recent.map((r)=>ChatRow.of(r)).toList());
      if(recent.isEmpty||_window?.pin!=pin)_window=null;
    }
    return serialize(()async{
      if(_memoryEnabled&&_persistedRaw==encoded)return;
      final raw=await store.read(key:_index(uid));
      final chats=raw==null?<String>[]:(jsonDecode(raw) as List).cast<String>();
      if(recent.isEmpty){
        await store.delete(key:key);chats.remove(chat);
      }else{
        chats.remove(chat);chats.add(chat);
        while(chats.length>8){await store.delete(key:'nexchat.history.cache.v1.$uid.${chats.removeAt(0)}');}
        await store.write(key:key,value:encoded);
      }
      await store.write(key:_index(uid),value:jsonEncode(chats));
      if(_memoryEnabled)_persistedRaw=encoded;
    });
  }
}
