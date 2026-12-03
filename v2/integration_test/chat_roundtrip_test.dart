import 'dart:convert';
import 'dart:io';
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
   // Let the real device-registration request finish before signing out.
   await tester.runAsync(()=>Future<void>.delayed(const Duration(seconds:3)));
   await tester.pump();
  }
  Future<void> logout()async{
   await tap(find.byIcon(Icons.logout));
   await waitFor(find.text('Войти'));
  }
  Future<String> verify()async{
   await tap(find.text('Сравнить код безопасности'));
   await waitFor(find.text('Коды совпадают'));
   final codes=tester.widgetList<SelectableText>(find.byType(SelectableText)).map((w)=>w.data??'').where((v)=>RegExp(r'^[a-f0-9]{64}$').hasMatch(v)).toList();
   expect(codes,isNotEmpty);
   final code=codes.last;
   await tap(find.text('Коды совпадают'));
   await waitFor(find.byIcon(Icons.send));
   return code;
  }
  Future<void> send(String value)async{
   await waitFor(find.byType(TextField));
   await tester.enterText(find.byType(TextField).last,value);
   await tap(find.byIcon(Icons.send));
   await waitFor(find.text(value));
  }
  Future<void> back()async{
   await tap(find.byTooltip('Back').evaluate().isNotEmpty?find.byTooltip('Back'):find.byType(BackButton));
   await waitFor(find.text('Все чаты'));
  }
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
  final a=await verify();
  await send('QA encrypted hello from Alice');
  await back();await logout();
  await login('qa_bob');
  await tap(find.text('qa_alice'));
  final b=await verify();
  expect(a,b,reason:'Both accounts must see identical roster fingerprint');
  await waitFor(find.text('QA encrypted hello from Alice'));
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
  await tap(find.byIcon(Icons.settings));
  await waitFor(find.text('Настройки NEXCHAT'));
  await tester.scrollUntilVisible(find.byKey(const ValueKey('nexchat-version-footer')),400,scrollable:find.byType(Scrollable).first);
  final footer=find.byKey(const ValueKey('nexchat-version-footer'));
  await tester.tap(footer);await tester.pump(const Duration(milliseconds:60));await tester.tap(footer);
  await waitFor(find.text('Меню отладки'));
  print('QA: real two-account UI exchange, shared fingerprint, persisted history, saved message action and debug navigation completed');
 },timeout:const Timeout(Duration(minutes:10)));
}
