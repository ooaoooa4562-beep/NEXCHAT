import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/debug_menu.dart';
import 'package:nexchat/chat_preferences.dart';

void main(){
 testWidgets('Version footer opens debug only on double tap',(tester)async{
   var count=0;
   await tester.pumpWidget(MaterialApp(home:Scaffold(body:VersionFooter(onDebug:()=>count++))));
   final footer=find.byKey(const ValueKey('nexchat-version-footer'));
   await tester.tap(footer);
   await tester.pump(const Duration(milliseconds:400));
   expect(count,0);
   await tester.tap(footer);
   await tester.pump(const Duration(milliseconds:60));
   await tester.tap(footer);
   await tester.pump();
   expect(count,1);
   await tester.pumpWidget(const SizedBox.shrink());
   await tester.pump(const Duration(seconds:1));
 });
 test('Diagnostic logging accepts only known event codes and is bounded',(){
   final p=ChatPrefs('test');
   p.recordDiagnostic('chats.ok');
   expect(p.diagnosticEvents,isEmpty);
   p.diagnosticLogging=true;
   p.recordDiagnostic('secret arbitrary data');
   expect(p.diagnosticEvents,isEmpty);
   for(var i=0;i<110;i++){p.recordDiagnostic('chats.ok');}
   expect(p.diagnosticEvents.length,100);
   expect(p.diagnosticEvents.every((v)=>v.endsWith(' chats.ok')),isTrue);
   p.dispose();
 });
}
