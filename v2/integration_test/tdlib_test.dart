import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:nexchat/telegram_account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nexchat/telegram_native.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Bundled TDLib executes its JSON ABI and shuts down',
      (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('nex-td-qa');
      final key = base64Encode(
          List<int>.generate(32, (_) => Random.secure().nextInt(256)));
      try {
        for (var run = 0; run < 2; run++) {
          final client = TelegramNative.instance.open();
          try {
            await client
                .call('setLogVerbosityLevel', {'new_verbosity_level': 0});
            final version = await client.call('getOption', {'name': 'version'});
            expect(version['value'], matches(RegExp(r'^\d+\.\d+')));
            if(TelegramAccount.apiId<=0 || TelegramAccount.apiHash.isEmpty){
              expect((await client.call('getAuthorizationState'))['@type'],'authorizationStateWaitTdlibParameters');continue;
            }
            final waitPhone = client.updates.firstWhere((u) =>
                u['@type'] == 'updateAuthorizationState' &&
                u['authorization_state']?['@type'] ==
                    'authorizationStateWaitPhoneNumber');
            await client.call('setTdlibParameters', {
              'use_test_dc': false,
              'database_directory': dir.path,
              'files_directory': '${dir.path}/files',
              'database_encryption_key': key,
              'use_file_database': true,
              'use_chat_info_database': true,
              'use_message_database': true,
              'use_secret_chats': false,
              'api_id': TelegramAccount.apiId,
              'api_hash': TelegramAccount.apiHash,
              'system_language_code': 'en',
              'device_model': 'Android QA',
              'system_version': '35',
              'application_version': '2.0'
            });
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
      }
    });
    expect(tester.takeException(), isNull);
  });
}
