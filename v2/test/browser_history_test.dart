import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/nex_browser.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Recent visits stay in their account, deduplicate, restore and clear', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final a=VisitHistory('alice');
    for(final path in ['one','two','one']){await a.visit(Uri.https('example.org',path));}
    await a.visit(Uri.parse('file:///tmp/private'));
    final b=VisitHistory('bob');await b.load();
    expect(b.entries,isEmpty);
    final restored=VisitHistory('alice');await restored.load();
    expect(restored.entries,['https://example.org/one','https://example.org/two']);
    await a.clear();await restored.load();expect(restored.entries,isEmpty);
  });
}
