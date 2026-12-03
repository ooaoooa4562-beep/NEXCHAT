import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class LocalPin {
  static const storage=FlutterSecureStorage();
  final String uid;
  LocalPin(this.uid);
  String get key=>'nexchat.pin.v1.$uid';
  String get delayKey=>'$key.delay';
  Future<String?> read()=>storage.read(key:key);
  Future<List<int>> derive(String pin,List<int> salt) async {
    final derived=await Pbkdf2(macAlgorithm:Hmac.sha256(),iterations:210000,bits:256)
        .deriveKey(secretKey:SecretKey(utf8.encode(pin)),nonce:salt);
    return derived.extractBytes();
  }
  Future<bool> check(String pin) async {
    final raw=await read();
    if(raw==null)return true;
    final until=int.tryParse(await storage.read(key:delayKey)??'')??0;
    if(DateTime.now().millisecondsSinceEpoch<until)throw StateError('Подождите перед повторной попыткой');
    final record=jsonDecode(raw) as Map;
    final expected=base64Decode(record['hash'] as String);
    final actual=await derive(pin,base64Decode(record['salt'] as String));
    var diff=expected.length^actual.length;
    for(var i=0;i<min(expected.length,actual.length);i++){diff|=expected[i]^actual[i];}
    if(diff!=0){await storage.write(key:delayKey,value:(DateTime.now().millisecondsSinceEpoch+15000).toString());return false;}
    await storage.delete(key:delayKey);
    return true;
  }
  Future<void> setPin(String current,String next) async {
    if(!await check(current))throw StateError('Неверный текущий код');
    if(next.isEmpty){await storage.delete(key:key);return;}
    if(!RegExp(r'^\d{6}$').hasMatch(next))throw FormatException('Необходимо 6 цифр');
    final random=Random.secure();
    final salt=List<int>.generate(16,(_)=>random.nextInt(256));
    await storage.write(key:key,value:jsonEncode({'salt':base64Encode(salt),'hash':base64Encode(await derive(next,salt))}));
  }
}

Future<void> configurePin(BuildContext context,String uid) async {
  final store=LocalPin(uid);
  try {
    final enabled=await store.read()!=null;
    if(!context.mounted)return;
    final old=TextEditingController(),next=TextEditingController(),confirm=TextEditingController();
    bool remove=false;
    final result=await showDialog<List<String>>(context:context,builder:(context)=>StatefulBuilder(builder:(context,setDialog)=>AlertDialog(
      title:const Text('Код-пароль приложения'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('Код действует на этом устройстве при следующем входе. Не забудьте его.'),
        if(enabled)TextField(controller:old,obscureText:true,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Текущий PIN')),
        if(enabled)CheckboxListTile(value:remove,onChanged:(v)=>setDialog(()=>remove=v??false),title:const Text('Отключить код')),
        if(!remove)...[TextField(controller:next,obscureText:true,keyboardType:TextInputType.number,maxLength:6,decoration:const InputDecoration(labelText:'Новый PIN (6 цифр)')),TextField(controller:confirm,obscureText:true,keyboardType:TextInputType.number,maxLength:6,decoration:const InputDecoration(labelText:'Повторите PIN'))]
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),FilledButton(onPressed:(){
        if(!remove&&(!RegExp(r'^\d{6}$').hasMatch(next.text)||next.text!=confirm.text))return;
        Navigator.pop(context,[old.text,remove?'':next.text]);
      },child:const Text('Сохранить'))]
    )));
    old.dispose();next.dispose();confirm.dispose();
    if(result==null)return;
    await store.setPin(result[0],result[1]);
    if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Настройки код-пароля сохранены')));
  }catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
}

class PinGate extends StatefulWidget {
  final String uid;
  final Widget child;
  final Future<void> Function() logout;
  const PinGate({super.key,required this.uid,required this.child,required this.logout});
  @override State<PinGate> createState()=>_PinGateState();
}
class _PinGateState extends State<PinGate> {
  final input=TextEditingController();
  bool unlocked=false,busy=true;
  String? error;
  @override void initState(){super.initState();load();}
  Future<void> load() async {
    try{final absent=await LocalPin(widget.uid).read()==null;if(mounted)setState(()=>unlocked=absent);}
    catch(_){if(mounted)setState(()=>error='Не удалось открыть защищённое хранилище');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> unlock() async {
    if(busy)return;
    setState((){busy=true;error=null;});
    try {
      final ok=await LocalPin(widget.uid).check(input.text);
      if(mounted)setState((){unlocked=ok;error=ok?null:'Неверный PIN. Повторите через 15 секунд';input.clear();});
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override void dispose(){input.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    if(unlocked)return widget.child;
    return Scaffold(body:SafeArea(child:Center(child:SizedBox(width:320,child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Icon(Icons.lock_outline,size:64),const Text('Введите код-пароль NEXCHAT'),
      TextField(controller:input,enabled:!busy,obscureText:true,maxLength:6,keyboardType:TextInputType.number,onSubmitted:(_)=>unlock()),
      if(error!=null)Text(error!),
      FilledButton(onPressed:busy?null:unlock,child:const Text('Разблокировать')),
      TextButton(onPressed:busy?null:widget.logout,child:const Text('Выйти из аккаунта'))
    ]))))));
  }
}
