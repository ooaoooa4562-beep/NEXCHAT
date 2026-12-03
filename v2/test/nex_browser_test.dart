import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/nex_browser.dart';
void main(){
  test('message URLs are parsed without trailing sentence punctuation',(){
    final found=nexLinks('Посмотри https://example.org/test?a=1, и www.example.com.');
    expect(found.map((x)=>x.uri.toString()).toList(),['https://example.org/test?a=1','https://www.example.com']);
  });
  test('keeps balanced parentheses and excludes enclosing punctuation',(){
    final found=nexLinks('(https://example.org/a(b)).');
    expect(found.single.uri.toString(),'https://example.org/a(b)');
  });
  test('rejects unsafe or misleading navigation schemes',(){
    for(final value in ['javascript:alert(1)','file:///data/local/tmp','intent://app','https://user@example.org','https://','https://example.org\\@other.org','data:text/html,hi']){
      expect(nexWebUri(value),isNull,reason:value);
    }
  });
  test('does not make ordinary text a URL',(){
    expect(nexLinks('Обычный текст без ссылки'),isEmpty);
  });
}
