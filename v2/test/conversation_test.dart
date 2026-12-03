import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/conversation_tools.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('Draft writes keep their order and stay scoped to account and chat', () async {
    final draft = ChatDraft('a', 'chat');
    await Future.wait([draft.save('first'), draft.save('latest')]);
    expect(await ChatDraft('a', 'chat').load(), 'latest');
    expect(await ChatDraft('a', 'other').load(), '');
    expect(await ChatDraft('b', 'chat').load(), '');
    await draft.save('');
    expect(await draft.load(), '');
  });

  testWidgets('Private search pages by cursor and matches authenticated plaintext locally', (tester) async {
    final cursors = <String?>[];
    await tester.pumpWidget(MaterialApp(home: ConversationHistory(
      view: HistoryView.search, page: (cursor) async {
        cursors.add(cursor);
        if (cursor == null) {
          return List.generate(100,(i) => {'id':'$i','verified':false,'body':'phrase'});
        }
        return [{'id':'older','verified':true,'body':'My phrase','created_at':'2026-01-01T00:00:00Z'}];
      },
    )));
    await tester.enterText(find.byType(TextField), 'PHRASE');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(cursors, [null,'0']);
    expect(find.text('My phrase'), findsOneWidget);
  });
}
