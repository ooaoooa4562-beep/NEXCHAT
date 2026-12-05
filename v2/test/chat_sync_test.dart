import 'dart:async';
import 'dart:convert';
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
    expect(await b.establish('regular',expanded,secret:false),false);
    await b.trust('regular',expanded);
    expect(await b.decrypt(old,'regular','a',expanded),'Старая история');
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
  test('Two queued messages survive restart and a lost response without re-encryption',()async{
    final a=await makeDevice('alice','a1'),b=await makeDevice('bob','b1');
    final rows=[await entry(a),await entry(b)],multi=ReadyChat([]);
    multi.rosterRows.addAll(rows);
    await multi.trust('chat',rows);
    final pin=await multi.fingerprint('chat',rows);
    final firstSeen=Completer<void>(),disconnect=Completer<http.Response>();
    final attempts=<String>[];
    final first=ChatOutbox(multi,transport:MockClient((req)async{
      attempts.add(req.body);firstSeen.complete();return disconnect.future;
    }));
    await first.start();
    await first.enqueue('chat','one','id1',pin);
    await firstSeen.future;
    await first.enqueue('chat','two','id2',pin);
    expect(first.items.length,2);
    first.dispose();
    disconnect.complete(http.Response('',503));
    final second=ChatOutbox(multi,transport:MockClient((req)async{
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
