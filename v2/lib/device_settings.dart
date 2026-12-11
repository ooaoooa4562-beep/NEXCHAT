import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'multi_e2ee.dart';

class DeviceSettings extends StatefulWidget {
 final MultiE2ee multi;
 const DeviceSettings({super.key,required this.multi});
 @override State<DeviceSettings> createState()=>_DeviceSettingsState();
}
class _DeviceSettingsState extends State<DeviceSettings>{
 List<Map<String,dynamic>> rows=[];
 bool busy=true;
 String? error;
 MultiE2ee get multi=>widget.multi;
 @override void initState(){super.initState();reload();}
 Future<void> reload() async{
  if(mounted)setState((){busy=true;error=null;});
  try{
   await multi.register('NEXCHAT / ${Platform.operatingSystem}');
   final list=await multi.devices();
   if(mounted)setState(()=>rows=list);
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> showCode(Map<String,dynamic> d) async{
  late final String code;
  try{code=await multi.deviceCode(d);}catch(e){if(mounted)setState(()=>error=e.toString());return;}
  if(!mounted)return;
  await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
   title:const Text('Код устройства'),
   content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    const Text('Код позволяет проверить ключи этого устройства. Ручное подтверждение для входа больше не требуется.'),
    const SizedBox(height:12),SelectableText(code,textAlign:TextAlign.center,style:const TextStyle(fontFamily:'monospace',fontSize:18))
   ])),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Закрыть'))]
  ));
 }
 Future<void> perform(Map<String,dynamic> d,String action) async{
  if(busy)return;
  setState(()=>busy=true);
  try{await multi.action(d,action);await reload();}
  catch(e){if(mounted)setState((){error=e.toString();busy=false;});}
 }
 Future<void> revoke(Map<String,dynamic> d) async{
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Отозвать устройство?'),content:const Text('Устройство перестанет получать новые сообщения. Уже полученные данные удалённо стереть нельзя.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Отозвать'))]));
  if(yes==true&&mounted)await perform(d,'revoke');
 }
 @override Widget build(BuildContext context){
  final active=multi.device?['state']=='active';
  return Scaffold(appBar:AppBar(title:const Text('Устройства и сеансы'),actions:[IconButton(onPressed:busy?null:reload,icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(16),children:[
   const Text('До 5 устройств. После входа новое устройство активируется автоматически. Проверяйте список сеансов и отключайте незнакомые устройства. Секретные чаты сохраняют сверку кода безопасности.'),
   if(busy)const LinearProgressIndicator(),
   if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
   for(final d in rows)Card(child:Column(children:[
    ListTile(leading:const Icon(Icons.devices),title:Text(d['label'].toString()),subtitle:Text('${d['current']==true?'Это устройство · ':''}${switch(d['state']){'active'=>'Активно','pending'=>'Активируется при входе',_=>'Отозвано'}}')),
    if(d['current']==true&&d['state']!='revoked')TextButton(onPressed:busy?null:()=>showCode(d),child:const Text('Показать код устройства')),
    if(active&&d['current']!=true&&d['state']!='revoked')TextButton(onPressed:busy?null:()=>revoke(d),child:const Text('Отозвать')),
   ]))
  ]));
 }
}
