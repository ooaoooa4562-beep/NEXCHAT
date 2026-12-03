import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/e2ee.dart';

void main(){
 test('Two verified participants derive same key and decrypt',() async{
  final a=NexE2ee('alice'),b=NexE2ee('bob');
  final ap=await X25519().newKeyPair(),bp=await X25519().newKeyPair();
  final ak=await a.publicKey(ap),bk=await b.publicKey(bp);
  expect(await a.fingerprint('chat','bob',ak,bk),await b.fingerprint('chat','alice',bk,ak));
  final ka=await a.chatKey(ap,bk,'chat'),kb=await b.chatKey(bp,ak,'chat');
  expect(await ka.extractBytes(),await kb.extractBytes());
  final e=await a.encrypt('Привет 👋',ka,'chat','alice');
  expect(await b.decrypt(e,kb,'chat','alice'),'Привет 👋');
  expect(e, isNot(contains('Привет')));
  final next=await a.encrypt('Привет 👋',ka,'chat','alice');
  expect(jsonDecode(e)['n'],isNot(jsonDecode(next)['n']));
  await expectLater(b.decrypt(e,kb,'chat','bob'),throwsA(anything));
  await expectLater(b.decrypt(e,kb,'other','alice'),throwsA(anything));
  final bad=jsonDecode(e) as Map<String,dynamic>;
  final tag=base64Decode(bad['t'] as String);tag[0]^=1;bad['t']=base64Encode(tag);
  await expectLater(b.decrypt(jsonEncode(bad),kb,'chat','alice'),throwsA(anything));
  final cp=await X25519().newKeyPair(),ck=await a.publicKey(cp);
  expect(await a.fingerprint('chat','bob',ak,ck),isNot(await a.fingerprint('chat','bob',ak,bk)));
  final wrong=await b.chatKey(bp,ck,'chat');
  await expectLater(b.decrypt(e,wrong,'chat','alice'),throwsA(anything));
 });
}
