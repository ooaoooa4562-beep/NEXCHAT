import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:nexchat/main.dart' as app;
import 'package:nexchat/e2ee.dart';
import 'package:nexchat/multi_e2ee.dart';
import 'package:nexchat/secure_store.dart';
import 'chat_roundtrip_test.dart' show QaTls;

void main(){
 IntegrationTestWidgetsFlutterBinding.ensureInitialized();
 testWidgets('Independent chat latency and real verified delivery QA',(tester) async{
  const url=String.fromEnvironment('API_URL');
  const ca=String.fromEnvironment('QA_CA');
  expect(url,'https://10.0.2.2:8443');
  expect(ca,isNotEmpty);
  final old=HttpOverrides.current;
  HttpOverrides.global=QaTls(ca);
  addTearDown(()=>HttpOverrides.global=old);
  final samples=<String,List<int>>{};
  void record(String name,Stopwatch clock){
   final ms=clock.elapsedMilliseconds;
   samples.putIfAbsent(name,()=>[]).add(ms);
   print('NEXCHAT_PERF $name ${ms}ms');
  }
  addTearDown((){
   for(final entry in samples.entries){
    final values=entry.value..sort();
    print('NEXCHAT_PERF_SUMMARY ${entry.key} n=${values.length} median_ms=${values[values.length~/2]} max_ms=${values.last}');
   }
  });
  Future<void> waitFor(Finder finder,{int seconds=40})async{
   final clock=Stopwatch()..start();
   while(clock.elapsed<Duration(seconds:seconds)){
    await tester.pump(const Duration(milliseconds:16));
    if(finder.evaluate().isNotEmpty)return;
    await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:25)));
   }
   fail('Timed out waiting for $finder');
  }
  Future<void> tap(Finder finder)async{
   await waitFor(finder);await tester.ensureVisible(finder.first);await tester.tap(finder.first);await tester.pump();
  }
  final peerLogin=await http.post(Uri.parse('$url/auth/login'),
      headers:{'Content-Type':'application/json'},
      body:jsonEncode({'email':'qa_perf_b@example.org','password':'QA-only-password-2026!'}));
  expect(peerLogin.statusCode,200);
  final peerToken=jsonDecode(peerLogin.body)['access_token'] as String;
  final peerHeaders={'Authorization':'Bearer $peerToken','Content-Type':'application/json'};
  final me=await http.get(Uri.parse('$url/auth/me'),headers:peerHeaders);
  expect(me.statusCode,200);
  final peer=MultiE2ee(NexE2ee(jsonDecode(me.body)['id'] as String),url,peerToken);
  addTearDown(peer.closeTransport);
  expect((await peer.register('QA peer'))['state'],'active');
  app.main();await tester.pump();
  await waitFor(find.text('Войти'));
  await tester.enterText(find.byType(TextFormField).at(0),'qa_perf_a@example.org');
  await tester.enterText(find.byType(TextFormField).at(1),'QA-only-password-2026!');
  await tap(find.text('Войти'));
  await waitFor(find.text('Все чаты'),seconds:60);
  await tap(find.byType(FloatingActionButton));
  await tester.enterText(find.byType(TextField).last,'qa_perf_b');
  final initial=Stopwatch()..start();
  await tap(find.text('Открыть'));
  await waitFor(find.byIcon(Icons.send));record('create_and_open_chat',initial);
  await waitFor(find.text('E2EE'));record('initial_history_synced',initial);
  final token=(await const SecureStore().read(key:'nexchat.auth.session.v1'))!;
  final list=await http.get(Uri.parse('$url/chats'),headers:{'Authorization':'Bearer $token'});
  expect(list.statusCode,200);
  final chat=(jsonDecode(list.body) as List).single['id'] as String;
  final roster=await peer.roster(chat);
  expect(await peer.establish(chat,roster,secret:false),isTrue);
  final socket=await WebSocket.connect('$url/ws/account'.replaceFirst('https:','wss:'));
  final frames=StreamIterator<dynamic>(socket);
  addTearDown(()async{await frames.cancel();await socket.close();});
  socket.add(jsonEncode({'token':peerToken,'sync':3,'typing':true}));
  Future<Map<String,dynamic>> nextFrame(bool Function(Map<String,dynamic>) matches)async{
   return (()async{
    while(await frames.moveNext()){
     final frame=Map<String,dynamic>.from(jsonDecode(frames.current as String) as Map);
     if(frame['type']=='error')fail('Peer subscription error: ${frame['status']}');
     if(matches(frame))return frame;
    }
    throw StateError('Peer socket closed');
   })().timeout(const Duration(seconds:30));
  }
  await nextFrame((f)=>f['type']=='ready');
  socket.add(jsonEncode({'op':'subscribe','id':1,'chat':chat}));
  await nextFrame((f)=>f['type']=='window');
  final sender=roster.firstWhere((d)=>d['user_id']!=peer.uid)['user_id'] as String;
  final typing=Stopwatch()..start();
  socket.add(jsonEncode({'op':'typing','id':1,'active':true}));
  await waitFor(find.text('печатает…'));record('typing_event',typing);
  socket.add(jsonEncode({'op':'typing','id':1,'active':false}));
  String lastText='';
  final seen=<String>{};
  for(var i=0;i<5;i++){
   final value='QA performance message $i';lastText=value;
   await tester.enterText(find.byType(TextField).last,value);
   await waitFor(find.byWidgetPredicate((w)=>w is IconButton&&w.onPressed!=null&&w.icon is Icon&&(w.icon as Icon).icon==Icons.send));
   final clock=Stopwatch()..start();
   await tester.tap(find.byIcon(Icons.send));await tester.pump();
   await waitFor(find.text(value));record('tap_to_visible',clock);
   final bubble=find.ancestor(of:find.text(value),matching:find.byWidgetPredicate((w)=>w is GestureDetector&&w.onLongPress!=null));
   await waitFor(find.descendant(of:bubble,matching:find.text('Отправлено')));
   record('tap_to_server_ack',clock);
   String? messageId;
   Map? received;
   await nextFrame((f){
    if(f['type']!='window')return false;
    for(final raw in f['upserts'] as List){
     final row=raw as Map;
     if(row['sender_id']==sender&&row['delivered']==false&&!seen.contains(row['id'])){
      messageId=row['id'] as String;received=row;return true;
     }
    }
    return false;
   });
   seen.add(messageId!);
   expect(await peer.decrypt(received!['body'] as String,chat,sender,roster),value);
   record('tap_to_verified_peer',clock);
   final receipt=await http.post(Uri.parse('$url/chats/$chat/delivered'),headers:peerHeaders,body:jsonEncode({'ids':[messageId]}));
   expect(receipt.statusCode,200);
   await waitFor(find.descendant(of:bubble,matching:find.text('Доставлено')));
   record('tap_to_delivery_confirmed',clock);
  }
  for(var i=0;i<3;i++){
   final exit=Stopwatch()..start();
   await tap(find.byType(BackButton));await waitFor(find.text('Все чаты'));record('exit_chat',exit);
   final open=Stopwatch()..start();
   await tap(find.text('qa_perf_b'));
   await waitFor(find.byIcon(Icons.send));record('reopen_chat_frame',open);
   await waitFor(find.text(lastText));record('reopen_history_visible',open);
   await waitFor(find.text('E2EE'));record('reopen_history_synced',open);
  }
  await tap(find.byType(BackButton));
  await tap(find.text('Избранное'));
  await waitFor(find.text('Личное зашифрованное хранилище'));
  await tester.enterText(find.byType(TextField).last,'QA private saved note');
  await tap(find.byIcon(Icons.send));await waitFor(find.text('Сохранено'));
  await tap(find.byType(BackButton));
  await tap(find.byIcon(Icons.settings));await tap(find.byIcon(Icons.logout));
  await waitFor(find.text('Войти'));
 },timeout:const Timeout(Duration(minutes:8)));
}
