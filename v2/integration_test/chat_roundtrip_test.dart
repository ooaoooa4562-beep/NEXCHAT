import 'dart:convert';
import 'dart:io';
import 'package:flutter/scheduler.dart';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:nexchat/attachments.dart';
import 'package:nexchat/e2ee.dart';
import 'package:nexchat/multi_e2ee.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nexchat/main.dart' as app;
import 'package:nexchat/secure_store.dart';

class QaTls extends HttpOverrides {
 final SecurityContext context;
 QaTls(String pem):context=SecurityContext(withTrustedRoots:true)..setTrustedCertificatesBytes(base64Decode(pem));
 @override HttpClient createHttpClient(SecurityContext? context)=>super.createHttpClient(context??this.context);
}

void main(){
 IntegrationTestWidgetsFlutterBinding.ensureInitialized();
 testWidgets('Two local QA accounts exchange verified encrypted messages in Android UI',(tester)async{
  const url=String.fromEnvironment('API_URL');
  const certificate=String.fromEnvironment('QA_CA');
  expect(url,'https://10.0.2.2:8443');
  expect(certificate,isNotEmpty);
  final previous=HttpOverrides.current;
  HttpOverrides.global=QaTls(certificate);
  addTearDown(()=>HttpOverrides.global=previous);
  Future<void> waitFor(Finder finder,{int seconds=45})async{
   final deadline=DateTime.now().add(Duration(seconds:seconds));
   while(DateTime.now().isBefore(deadline)){
    await tester.pump(const Duration(milliseconds:150));
    if(finder.evaluate().isNotEmpty)return;
    final captureError=find.byWidgetPredicate((w)=>w is Text&&
      ['Не удалось создать чат.', 'Не удалось отправить запись.', 'Не удалось начать запись.', 'Запись прервана', 'Вложение не отправлено'].any((v)=>w.data?.startsWith(v)??false));
    if(captureError.evaluate().isNotEmpty)fail(tester.widget<Text>(captureError.first).data!);
    await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:120)));
   }
   fail('Timed out waiting for $finder');
  }
  Future<void> tap(Finder f)async{await waitFor(f);await tester.ensureVisible(f.first);await tester.tap(f.first);await tester.pump();}
  Future<void> login(String user)async{
   await waitFor(find.text('Войти'));
   final fields=find.byType(TextFormField);
   await tester.enterText(fields.at(0),'$user@example.org');
   await tester.enterText(fields.at(1),'QA-only-password-2026!');
   await tap(find.text('Войти'));
   await waitFor(find.text('Все чаты'),seconds:60);
   await waitFor(find.text('Моя история'));
   await tap(find.text('Контакты'));
   await waitFor(find.text('Добавить контакт'));
   await tap(find.text('Чаты'));
   await waitFor(find.text('Все чаты'));
   // Let the real device-registration request finish before signing out.
   await tester.runAsync(()=>Future<void>.delayed(const Duration(seconds:3)));
   await tester.pump();
  }
  Future<void> logout()async{
   await tap(find.byIcon(Icons.settings));
   await waitFor(find.text('Настройки NEXCHAT'));
   await tap(find.byIcon(Icons.logout));
   await waitFor(find.text('Войти'));
  }
  final sendEnabled=find.byWidgetPredicate((w)=> w is IconButton&&w.onPressed!=null&&w.icon is Icon&&(w.icon as Icon).icon==Icons.send);
  Future<String> verify({bool secret=false})async{
   await tap(secret?find.text('Сравнить код безопасности'):find.byTooltip('Код безопасности'));
   await waitFor(find.text('Коды совпадают'));
   final codes=tester.widgetList<SelectableText>(find.byType(SelectableText)).map((w)=>w.data??'').where((v)=>RegExp(r'^[a-f0-9]{64}$').hasMatch(v)).toList();
   expect(codes,isNotEmpty);
   final code=codes.last;
   await tap(find.text('Коды совпадают'));
   await waitFor(sendEnabled);
   return code;
  }
  Future<void> send(String value)async{
   await waitFor(sendEnabled);
   await waitFor(find.byType(TextField));
   await tester.enterText(find.byType(TextField).last,value);
   await tap(find.byIcon(Icons.send));
   await waitFor(find.text(value));
   await waitFor(find.text('Отправлено'));
  }
  final document=Uint8List.fromList(utf8.encode('QA private document payload'));
  Future<void> documentRoundtrip({required bool send})async{
   final token=(await const SecureStore().read(key:'nexchat.auth.session.v1'))!;
   final headers={'Authorization':'Bearer $token'};
   final me=jsonDecode((await http.get(Uri.parse('$url/auth/me'),headers:headers)).body);
   final chats=jsonDecode((await http.get(Uri.parse('$url/chats'),headers:headers)).body) as List;
   final chat=chats.singleWhere((c)=>c['secret']==false)['id'] as String;
   final multi=MultiE2ee(NexE2ee(me['id'] as String),url,token);
   addTearDown(multi.closeTransport);
   await multi.register('NEXCHAT / android');
   final roster=await multi.roster(chat);
   expect(await multi.trusted(chat,roster),isTrue);
   final path='$url/chats/$chat';
   if(send){
     final sealed=await PrivateAttachment.seal('roundtrip.txt',document,chat);
     final id=multi.newId();
     final envelope=await multi.encrypt(await sealed.file.descriptor(),chat,roster,messageId:id);
     final client=HttpClient();
     try{await uploadMedia(client,Uri.parse('$path/attachments'),token,id,envelope,sealed.ciphertext,(_){},()=>false,(_,__){});}
     finally{client.close(force:true);}
   }else{
     final rows=jsonDecode((await http.get(Uri.parse('$path/messages'),headers:headers)).body) as List;
     var found=false;
     for(final row in rows.where((r)=>r['has_attachment']==true)){
       final descriptor=await multi.decrypt(row['body'],chat,row['sender_id'],roster);
       final file=PrivateAttachment.parse(descriptor);
       if(file.name!='roundtrip.txt')continue;
       final bytes=await http.get(Uri.parse('$path/messages/${row['id']}/attachment'),headers:headers);
       expect(bytes.statusCode,200);
       expect(await file.open(bytes.bodyBytes,chat),orderedEquals(document));found=true;
     }
     expect(found,isTrue);
   }
  }
  Future<void> back()async{
   await tap(find.byTooltip('Back').evaluate().isNotEmpty?find.byTooltip('Back'):find.byType(BackButton));
   await waitFor(find.text('Все чаты'));
  }
  final frameMicros=<int>[];
  void frames(List<FrameTiming> batch){frameMicros.addAll(batch.map((f)=>f.totalSpan.inMicroseconds));}
  SchedulerBinding.instance.addTimingsCallback(frames);
  addTearDown(()=>SchedulerBinding.instance.removeTimingsCallback(frames));
  app.main();await tester.pump();
  await login('qa_bob');
  final saved=await const SecureStore().read(key:'nexchat.auth.session.v1');
  expect(saved,isNotNull);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  app.main();await tester.pump();
  await waitFor(find.text('Все чаты'),seconds:60);
  expect(await const SecureStore().read(key:'nexchat.auth.session.v1'),saved);
  await logout();
  expect(await const SecureStore().read(key:'nexchat.auth.session.v1'),isNull);
  await login('qa_alice');
  await tap(find.byType(FloatingActionButton));
  await waitFor(find.byType(TextField));
  await tester.enterText(find.byType(TextField).last,'qa_bob');
  await tap(find.text('Открыть'));
  await send('QA encrypted hello from Alice');
  final a=await verify();
  await documentRoundtrip(send:true);
  await tap(find.byTooltip('Прикрепить файл'));
  await tap(find.text('Голосовое сообщение'));
  await tap(find.text('Начать запись').hitTestable());
  await waitFor(find.text('Остановить'));
  await tester.runAsync(()=>Future<void>.delayed(const Duration(seconds:2)));
  await tap(find.text('Остановить'));
  final sendRecording=find.widgetWithText(FilledButton,'Отправить зашифрованное сообщение');
  await waitFor(sendRecording);
  await waitFor(find.byElementPredicate((e)=>e.widget is FilledButton &&
      (e.widget as FilledButton).onPressed!=null && sendRecording.evaluate().contains(e)));
  await tap(sendRecording);
  const voice='🎙 Голосовое сообщение · Воспроизвести';
  await waitFor(find.text(voice));
  await back();await logout();
  await login('qa_bob');
  await tap(find.text('qa_alice'));
  await waitFor(find.text('QA encrypted hello from Alice'));
  await documentRoundtrip(send:false);
  await tap(find.text(voice));await tap(find.byIcon(Icons.play_arrow));await waitFor(find.byIcon(Icons.pause));
  await tap(find.text('Закрыть'));
  final b=await verify();
  expect(a,b,reason:'Both accounts must see identical roster fingerprint');
  await send('QA encrypted reply from Bob');
  await back();await logout();
  await login('qa_alice');
  await tap(find.text('qa_bob'));
  await waitFor(find.text('QA encrypted reply from Bob'));
  expect(find.text('QA encrypted hello from Alice'),findsOneWidget);
  await tester.longPress(find.text('QA encrypted reply from Bob'));
  await tester.pump();
  await tap(find.text('Добавить в избранное'));
  await tester.runAsync(()=>Future<void>.delayed(const Duration(seconds:3)));
  await tester.pump();
  await back();
  await tap(find.byType(FloatingActionButton));
  await waitFor(find.byType(TextField));
  await tester.enterText(find.byType(TextField).last,'qa_bob');
  await tap(find.text('Секретный чат').hitTestable());
  await waitFor(find.byWidgetPredicate((w)=>w is SwitchListTile&&w.value));
  expect(tester.widget<EditableText>(find.byType(EditableText).last).controller.text,'qa_bob');
  await tap(find.text('Открыть').hitTestable());
  await waitFor(find.text('Сравнить код безопасности'));
  expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton,Icons.send)).onPressed,isNull);
  final privateCode=await verify(secret:true);
  expect(privateCode,isNot(equals(a)));
  await send('QA encrypted secret from Alice');
  await back();
  await tap(find.byIcon(Icons.settings));
  await waitFor(find.text('Настройки NEXCHAT'));
  await tester.scrollUntilVisible(find.byKey(const ValueKey('nexchat-version-footer')),400,scrollable:find.byType(Scrollable).first);
  final footer=find.byKey(const ValueKey('nexchat-version-footer'));
  await tester.tap(footer);await tester.pump(const Duration(milliseconds:60));await tester.tap(footer);
  await waitFor(find.text('Меню отладки'));
  if(frameMicros.isNotEmpty){
    frameMicros.sort();final p95=frameMicros[((frameMicros.length-1)*.95).round()];
    print('QA overall debug UI frames count=${frameMicros.length} p95_us=$p95 over_16_7ms=${frameMicros.where((t)=>t>16667).length}');
  }
  print('QA: real two-account UI exchange, shared fingerprint, persisted history, saved message action and debug navigation completed');
 },timeout:const Timeout(Duration(minutes:10)));
}
