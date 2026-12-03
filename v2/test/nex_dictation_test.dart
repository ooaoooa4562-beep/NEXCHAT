import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nexchat/nex_dictation.dart';
void main(){
 test('dictation preserves the existing draft and inserts at caret',(){
  final result=insertDictation(const TextEditingValue(text:'Привет',selection:TextSelection.collapsed(offset:6)),'как дела');
  expect(result.text,'Привет как дела');
  expect(result.selection.baseOffset,result.text.length);
 });
 test('selected text can be replaced without losing surrounding text',(){
  final result=insertDictation(const TextEditingValue(text:'Hi wrong friend',selection:TextSelection(baseOffset:3,extentOffset:8)),'dear');
  expect(result.text,'Hi dear friend');
 });
 test('empty recognition does not modify existing draft',(){
  const draft=TextEditingValue(text:'Hi');
  expect(insertDictation(draft,'  '),draft);
 });
 test('UTF-8 size limit applies to inserted text',(){
  const value=TextEditingValue(text:'Привет');
  expect(dictationFits(value,6),isFalse);
  expect(dictationFits(value,12),isTrue);
 });
}
