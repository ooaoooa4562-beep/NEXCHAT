import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:nexchat/media_queue.dart';
import 'package:nexchat/connection_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexchat/chat_outbox.dart';
import 'package:nexchat/e2ee.dart';
import 'package:nexchat/multi_e2ee.dart';
import 'multi_e2ee_test.dart' show makeDevice,entry;

class ReadyChat extends MultiE2ee {
  ReadyChat(this.rosterRows):super(NexE2ee('alice'),'https://localhost','test'){device={'state':'active'};}
  final List<ChatRow> rosterRows;
  @override Future<List<ChatRow>> roster(String chat)async=>rosterRows;
  int encryptions=0;
  @override Future<String> encrypt(String text,String chat,List<ChatRow> rows,{String? messageId})async{
    encryptions++;return 'sealed-$messageId';
  }
}
void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(()=>FlutterSecureStorage.setMockInitialValues({}));
  test('Roster fingerprint keeps the wire format used by existing device pins',()async{
    final multi=MultiE2ee(NexE2ee('alice'),'https://localhost','test');
    final code=await multi.fingerprint('chat',[
      {'id':'aa','user_id':'alice','encryption_key':'en1','signing_key':'si1'},
      {'id':'bb','user_id':'bob','encryption_key':'en2','signing_key':'si2'}
    ]);
    expect(code,'36e2412258104aed6785eebea64b9fb708e5ade10a4d8d048114a59630953f0d');
  });
  test('First-use trust, optional comparison, mandatory secret verification and old ciphertext',()async{
    final a=await makeDevice('a','a1'),b=await makeDevice('b','b1');
    final rows=[await entry(a),await entry(b)];
    expect(await a.establish('regular',rows,secret:false),true);
    expect(await b.establish('regular',rows,secret:false),true);
    final old=await a.encrypt('Старая история','regular',rows);
    expect(await b.establish('secret',rows,secret:true),false);
    await b.trust('secret',rows);
    expect(await b.establish('secret',rows,secret:true),true);
    final expanded=[...rows,await entry(await makeDevice('a','a2'))];
    expect(await b.establish('regular',expanded,secret:false),true);
    expect(await b.trusted('regular',expanded),true);
    expect(await b.establish('secret',expanded,secret:true),false);
    expect(await b.trusted('secret',rows),true);
    final outsider=await entry(await makeDevice('eve','e1'));
    expect(await b.establish('regular',[...expanded,outsider],secret:false),false);
    expect(await b.trusted('regular',expanded),true);
    expect(await b.decrypt(old,'regular','a',expanded),'Старая история');
  });
  test('Legacy ciphertext reopens with the previously compared peer key',()async{
    final a=await makeDevice('alice','a1'),b=await makeDevice('bob','b1');
    final aliceKey=await a.core.publicKey(await a.core.identity());
    final bobKey=await b.core.publicKey(await b.core.identity());
    final key=await a.core.chatKey(await a.core.identity(),bobKey,'old-chat');
    final envelope=await a.core.encrypt('История v1',key,'old-chat','alice');
    await expectLater(b.core.openLegacy(envelope,'old-chat','alice','alice'),throwsStateError);
    await b.core.pin('alice',aliceKey);
    expect(await b.core.openLegacy(envelope,'old-chat','alice','alice'),'История v1');
    await expectLater(b.core.openLegacy(envelope,'another-chat','alice','alice'),throwsA(anything));
  });
  test('Private cache excludes expiring, unverified, legacy-unknown expiry and other accounts',()async{
    final cache=ChatCache('a','chat');
    await cache.save('key',[
      {'id':'a','verified':true,'body':'confirmed','expires_at':null},
      {'id':'b','verified':true,'expires_at':'2030-01-01'},
      {'id':'c','verified':true},{'id':'d','verified':false,'expires_at':null}
    ]);
    expect((await cache.load('key')).map((r)=>r['id']),['a']);
    expect(await cache.load('changed'),isEmpty);
    expect(await ChatCache('b','chat').load('key'),isEmpty);
  });
  test('Warm history remains bounded, follows pin and updates immediately',()async{
    final cache=ChatCache('warm','chat',memory:true);
    final rows=List.generate(50,(i)=><String,dynamic>{
      'id':'$i','verified':true,'body':'message $i','expires_at':null
    });
    await cache.save('pin',rows);
    expect((await cache.load('pin')).map((r)=>r['id']),List.generate(40,(i)=>'${i+10}'));
    expect(await cache.load('wrong'),isEmpty);
    final update=cache.save('pin',rows.take(1).toList());
    expect((await cache.load('pin')).single['id'],'0');
    await update;
    final deletion=cache.save('pin',[]);
    expect(await cache.load('pin'),isEmpty);
    await deletion;
    cache.forgetMemory();
    expect(await cache.load('pin'),isEmpty);
  });
  test('Reopen cache is bounded and tied to the verified roster',()async{
    final cache=ChatCache('warm','resume',memory:true);
    final rows=<ChatRow>[
      {'id':'ok','verified':true,'body':'text','expires_at':null},
      {'id':'file','verified':true,'body':'file','file':'descriptor','expires_at':null},
      {'id':'expiry','verified':true,'body':'text','expires_at':'2030-01-01'},
      {'id':'bad','verified':false,'body':'text','expires_at':null},
    ];
    await cache.save('pin',rows);
    expect(cache.peek()!.rows.single['id'],'ok');
    final decoded={for(final row in rows)row['id'] as String:row};
    final wire={for(final row in rows)row['id'] as String:<String,dynamic>{'body':'cipher','has_attachment':row['id']=='file'}};
    cache.rememberWindow('pin',wire,decoded,{for(final id in wire.keys)id:'version'});
    expect(cache.resume('wrong'),isNull);
    final resumed=cache.resume('pin')!;
    expect(resumed.versions.keys,['ok']);
    resumed.decoded['ok']!['body']='changed';
    expect(cache.resume('pin')!.decoded['ok']!['body'],'text');
    cache.clearWindow();
    expect(cache.resume('pin'),isNull);
    cache.forgetMemory();
    expect(cache.peek(),isNull);
  });
  test('Encrypted media survives queue restart and rejects a damaged sidecar before connecting',()async{
    final dir=await Directory.systemTemp.createTemp('media-queue-');
    addTearDown(()=>dir.delete(recursive:true));
    final rows=[await entry(await makeDevice('alice','a1')),await entry(await makeDevice('bob','b1'))];
    final multi=ReadyChat(rows);
    await multi.trust('chat',rows);
    final cm=ConnectionManager('https://localhost','test');
    addTearDown(cm.dispose);
    int connections=0;
    MediaQueue create()=>MediaQueue(multi,cm,directory:dir,makeClient:(){connections++;throw StateError('No network expected');});
    final first=create()..pause(true);
    await first.enqueue('chat','private.m4a',Uint8List.fromList(utf8.encode('confidential voice bytes')));
    expect(first.has('chat'),isTrue);
    await expectLater(first.enqueue('chat','another.m4a',Uint8List(1)),throwsStateError);
    first.dispose();
    final sidecar=await dir.list(recursive:true).where((f)=>f.path.endsWith('.enc')).single as File;
    final bytes=await sidecar.readAsBytes();
    expect(latin1.decode(bytes),isNot(contains('confidential voice bytes')));
    bytes[0]^=1;
    await sidecar.writeAsBytes(bytes,flush:true);
    final next=create();
    addTearDown(next.dispose);
    final failed=Completer<void>();
    next.addListener((){if(next.failed('chat')&&!failed.isCompleted)failed.complete();});
    await next.start();
    await failed.future.timeout(const Duration(seconds:10));
    expect(connections,0);
    await next.discard('chat');
    expect(next.has('chat'),isFalse);
    expect(await sidecar.exists(),isFalse);
  });
  test('Two queued messages survive restart and a lost response without re-encryption',()async{
    final a=await makeDevice('alice','a1'),b=await makeDevice('bob','b1');
    final rows=[await entry(a),await entry(b)],multi=ReadyChat([]);
    multi.rosterRows.addAll(rows);
    await multi.trust('chat',rows);
    final pin=await multi.fingerprint('chat',rows);
    final firstSeen=Completer<void>(),disconnect=Completer<http.Response>();
    final attempts=<String>[];
    final directory=await Directory.systemTemp.createTemp('nexchat-journal-test-');
    addTearDown(()=>directory.delete(recursive:true));
    final first=ChatOutbox(multi,directory:directory,transport:MockClient((req)async{
      attempts.add(req.body);firstSeen.complete();return disconnect.future;
    }));
    await first.start();
    await first.enqueue('chat','one','id1',pin);
    await firstSeen.future;
    await first.enqueue('chat','two','id2',pin);
    expect(first.items.length,2);
    first.dispose();
    disconnect.complete(http.Response('',503));
    final second=ChatOutbox(multi,directory:directory,transport:MockClient((req)async{
      attempts.add(req.body);
      return http.Response(jsonEncode({'id':jsonDecode(req.body)['retry_id']}),201);
    }));
    final empty=Completer<void>();
    second.addListener((){if(second.items.isEmpty&&!empty.isCompleted)empty.complete();});
    await second.start();await empty.future.timeout(const Duration(seconds:3));
    expect(attempts,[attempts.first,attempts.first,contains('id2')]);
    expect(multi.encryptions,2);
    second.dispose();
  });
}
