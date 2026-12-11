import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/e2ee.dart';
import 'package:nexchat/multi_e2ee.dart';

class TestIdentity extends NexE2ee {
 final SimpleKeyPair pair;
 TestIdentity(super.userId,this.pair);
 @override Future<SimpleKeyPair> identity() async=>pair;
}
class TestDevice extends MultiE2ee {
 final SimpleKeyPair sigPair;
 TestDevice(NexE2ee core,this.sigPair):super(core,'https://example.invalid','test');
 @override Future<SimpleKeyPair> signing() async=>sigPair;
}
Future<TestDevice> makeDevice(String uid,String id) async{
 final core=TestIdentity(uid,await X25519().newKeyPair());
 final d=TestDevice(core,await Ed25519().newKeyPair());
 d.device={'id':id,'state':'active'};
 return d;
}
Future<Map<String,dynamic>> entry(TestDevice d) async=>{'id':d.device!['id'],'user_id':d.uid,'encryption_key':await d.core.publicKey(await d.core.identity()),'signing_key':base64Encode((await (await d.signing()).extractPublicKey()).bytes)};
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 setUp(()=>FlutterSecureStorage.setMockInitialValues({}));
 test('Saved messages encrypt and decrypt on one own device',()async{
   final a=await makeDevice('saved','a1');
   final rows=[{...await entry(a),'chat_saved':true}];
   expect(await a.establish('saved-chat',rows,secret:false),isTrue);
   final envelope=await a.encrypt('private note','saved-chat',rows);
   expect(envelope,isNot(contains('private note')));
   expect(await a.decrypt(envelope,'saved-chat','saved',rows),'private note');
 });
 test('Ordinary chats accept new authenticated devices, secret chats still require comparison',()async{
  final a=await makeDevice('alice','a1'),b=await makeDevice('bob','b1'),b2=await makeDevice('bob','b2');
  final old=[await entry(a),await entry(b)];
  final next=[...old,await entry(b2)];
  expect(await a.establish('ordinary',old,secret:false),isTrue);
  await a.trust('secret',old);
  expect(await a.establish('ordinary',next,secret:false),isTrue);
  expect(await a.establish('secret',next,secret:true),isFalse);
  final changed=next.map((d)=>d['id']=='b1'?{...d,'signing_key':next.last['signing_key']}:d).toList();
  await expectLater(a.establish('ordinary',changed,secret:false),throwsA(anything));
 });
 test('All verified devices get individual signed ciphertext; later devices cannot read earlier messages',()async{
  final a=await makeDevice('alice','a1'),a2=await makeDevice('alice','a2'),b=await makeDevice('bob','b1'),newDevice=await makeDevice('bob','b2');
  final rows=[await entry(a),await entry(a2),await entry(b)];
  for(final d in [a,a2,b]){await d.trust('chat',rows);}
  final envelope=await a.encrypt('Привет 👋','chat',rows);
  for(final d in [a,a2,b]){expect(await d.decrypt(envelope,'chat','alice',rows),'Привет 👋');}
  expect(envelope,isNot(contains('Привет')));
  final outer=jsonDecode(envelope) as Map<String,dynamic>;
  final sig=base64Decode(outer['sig'] as String);sig[0]^=1;outer['sig']=base64Encode(sig);
  await expectLater(b.decrypt(jsonEncode(outer),'chat','alice',rows),throwsA(anything));
  await expectLater(b.decrypt(envelope,'chat','bob',rows),throwsA(anything));
  final changed=[...rows,await entry(newDevice)];
  expect(await a.trusted('chat',changed),isFalse);
  await expectLater(a.encrypt('not allowed','chat',changed),throwsA(anything));
  for(final d in [a,a2,b,newDevice]){await d.trust('chat',changed);}
  await expectLater(newDevice.decrypt(envelope,'chat','alice',changed),throwsA(anything));
  final revoked=[await entry(a),await entry(b),await entry(newDevice)];
  for(final d in [a,b,newDevice]){await d.trust('chat',revoked);}
  final next=await a.encrypt('new','chat',revoked);
  expect(await b.decrypt(next,'chat','alice',revoked),'new');
  await expectLater(a2.decrypt(next,'chat','alice',revoked),throwsA(anything));
 });
}
