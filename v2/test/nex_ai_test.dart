import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/nex_ai.dart';

void main(){
 test('Local dictionary replaces whole words and preserves capitalization',(){
  expect(neutralizeLocal('Говно, ГОВНО и говном.'),'Экскременты, ЭКСКРЕМЕНТЫ и экскрементами.');
  expect(neutralizeLocal('Сука, это хуйня!'),'Негодяй, это ерунда!');
  expect(neutralizeLocal('сукач, добрый день'),'сукач, добрый день');
 });
}
