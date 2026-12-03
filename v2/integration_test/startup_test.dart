import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nexchat/main.dart' as app;
import 'package:nexchat/secure_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Native runner opens login and round-trips protected storage', (tester) async {
    const storage = SecureStore();
    final key = 'nexchat.integration.${DateTime.now().microsecondsSinceEpoch}';
    try {
      await storage.write(key:key,value:'storage probe');
      expect(await storage.read(key:key),'storage probe');
    } finally {
      await storage.delete(key:key);
    }
    app.main();
    await tester.pumpAndSettle();
    expect(find.text('Войти'),findsOneWidget);
    await tester.tap(find.text('Нет аккаунта? Регистрация'));
    await tester.pumpAndSettle();
    expect(find.text('Зарегистрироваться'), findsOneWidget);
  });
}
