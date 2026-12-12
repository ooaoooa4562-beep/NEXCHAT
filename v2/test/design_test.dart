import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nexchat/main.dart';
import 'package:nexchat/nex_style.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Sign-in, registration, back and theme at 320 px $brightness',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues(
          {'nexchat.theme.mode.v1': brightness.name});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 650);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(const NexChat());
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(find.byType(NexMark))).brightness,
          brightness);
      final register = find.text('Нет аккаунта? Регистрация');
      await tester.ensureVisible(register);
      await tester.pumpAndSettle();
      await tester.tap(register);
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(3));
      final back = find.text('Уже есть аккаунт? Войти');
      await tester.ensureVisible(back);
      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Bad profile photo falls back to initials', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: nexTheme(Brightness.light),
        home: const Scaffold(body: NexAvatar('Никита Никитин', photo: '?'))));
    expect(find.text('НН'), findsOneWidget);
  });
}
