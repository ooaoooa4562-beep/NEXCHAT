import 'package:nexchat/telegram_session.dart';
import 'dart:io';
import 'package:nexchat/secure_store.dart';
import 'package:nexchat/telegram_account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'dart:convert';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Bundled TDLib executes its JSON ABI and shuts down',
      (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('nex-td-qa');
      final scope = dir.uri.pathSegments.where((v) => v.isNotEmpty).last;
      try {
        for (var run = 0; run < 2; run++) {
          final lease = await TelegramSession.acquire(dir, scope);
          final client = lease.open();
          try {
            await client
                .call('setLogVerbosityLevel', {'new_verbosity_level': 0});
            final version = await client.call('getOption', {'name': 'version'});
            expect(version['value'], matches(RegExp(r'^\d+\.\d+')));
            if (TelegramAccount.apiId <= 0 || TelegramAccount.apiHash.isEmpty) {
              expect((await client.call('getAuthorizationState'))['@type'],
                  'authorizationStateWaitTdlibParameters');
              continue;
            }
            final waitPhone = client.updates.firstWhere((u) =>
                u['@type'] == 'updateAuthorizationState' &&
                u['authorization_state']?['@type'] ==
                    'authorizationStateWaitPhoneNumber');
            await client.call(
                'setTdlibParameters',
                lease.parameters(
                    TelegramAccount.apiId, TelegramAccount.apiHash));
            await waitPhone.timeout(const Duration(seconds: 25));
            expect((await client.call('getAuthorizationState'))['@type'],
                'authorizationStateWaitPhoneNumber');
          } finally {
            client.close();
            await client.closed.future.timeout(const Duration(seconds: 30));
          }
        }
      } finally {
        await dir.delete(recursive: true);
        await const SecureStore().delete(
            key:
                'nexchat.telegram.db.v1.${base64Url.encode(utf8.encode(scope))}');
      }
    });
    expect(tester.takeException(), isNull);
  });
}
