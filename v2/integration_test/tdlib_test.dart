import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nexchat/telegram_native.dart';

void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Bundled TDLib executes its JSON ABI and shuts down', (tester) async {
    await tester.runAsync(() async {
      final client=TelegramNative.instance.open();
      try {
        final version=await client.call('getOption',{'name':'version'});
        expect(version['@type'],'optionValueString');
        expect(version['value'],matches(RegExp(r'^\d+\.\d+')));
        final state=await client.call('getAuthorizationState');
        expect(state['@type'],'authorizationStateWaitTdlibParameters');
      } finally {
        client.close();
        await client.closed.future.timeout(const Duration(seconds:30));
      }
    });
    expect(tester.takeException(), isNull);
  });
}
