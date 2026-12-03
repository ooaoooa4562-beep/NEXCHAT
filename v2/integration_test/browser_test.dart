import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nexchat/nex_browser.dart';

void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Open project HTTPS page in embedded browser and visit it from history', (tester)async{
    final address=Uri.https('nexchat-api-wxqg.onrender.com','/health');
    final user='browser-qa-${DateTime.now().microsecondsSinceEpoch}';
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:NexLinkText(address.toString(),account:user))));
    await tester.tap(find.text(address.toString()));await tester.pump();
    final visits=VisitHistory(user);
    final deadline=DateTime.now().add(const Duration(seconds:120));
    var loaded=false;
    while(!loaded&&DateTime.now().isBefore(deadline)){
      await tester.pump(const Duration(milliseconds:250));
      final surfaces=find.byType(InAppWebView);
      if(surfaces.evaluate().isNotEmpty){
        await visits.load();loaded=visits.entries.contains(address.toString());
      }
      if(!loaded)await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:500)));
    }
    expect(loaded,isTrue);
    await tester.tap(find.byTooltip('История посещений'));await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile,address.toString()),findsOneWidget);
    await VisitHistory(user).clear();
  });
}
