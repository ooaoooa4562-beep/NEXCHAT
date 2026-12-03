import 'dart:convert';
import 'chat_preferences.dart';
import 'experimental_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

class PrivacySettings extends StatefulWidget{
 final String base,token;
 final ChatPrefs? prefs;
 const PrivacySettings({super.key,required this.base,required this.token,this.prefs});
 @override State<PrivacySettings> createState()=>_PrivacySettingsState();
}
class _PrivacySettingsState extends State<PrivacySettings>{
 Map<String,dynamic>? privacy;
 List<dynamic> blocked=[],sessions=[];
 bool busy=true;
 String? error;
 Future<dynamic> request(String path,{String method='GET',Map<String,dynamic>? body}) async{
  final uri=Uri.parse('${widget.base}$path');
  final headers={'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'};
  final r=await (method=='PUT'?http.put(uri,headers:headers,body:jsonEncode(body??{})):method=='DELETE'?http.delete(uri,headers:headers):http.get(uri,headers:headers)).timeout(const Duration(seconds:30));
  if(r.statusCode!=200)throw Exception('Ошибка сервера: ${r.statusCode}');
  return jsonDecode(r.body);
 }
 @override void initState(){super.initState();reload();}
 Future<void> reload() async{
  if(mounted)setState((){busy=true;error=null;});
  try{
   final p=await request('/privacy'),b=await request('/privacy/blocked'),s=await request('/sessions');
   if(mounted)setState((){privacy=Map<String,dynamic>.from(p);blocked=b as List;sessions=s as List;});
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> action(String path,String method,{Map<String,dynamic>? body,bool confirm=false}) async{
  if(busy)return;
  if(confirm){
   final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Подтвердить завершение сеанса?'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Завершить'))]));
   if(yes!=true||!mounted)return;
  }
  setState(()=>busy=true);
  try{await request(path,method:method,body:body);await reload();}
  catch(e){if(mounted)setState((){error=e.toString();busy=false;});}
 }
 Future<void> blockUser() async{
  final c=TextEditingController();
  final user=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Заблокировать пользователя'),content:TextField(controller:c,decoration:const InputDecoration(prefixText:'@')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(ctx,c.text.trim().replaceFirst(RegExp(r'^@'),'')),child:const Text('Заблокировать'))]));
  c.dispose();
  if(user==null||!mounted||!RegExp(r'^[a-z0-9_]{3,32}$').hasMatch(user))return;
  await action('/privacy/blocked/$user','PUT');
 }
 Widget choice(String title,String key)=>ListTile(title:Text(title),trailing:DropdownButton<String>(value:privacy![key] as String,items:const [DropdownMenuItem(value:'all',child:Text('Все')),DropdownMenuItem(value:'chats',child:Text('Существующие чаты')),DropdownMenuItem(value:'none',child:Text('Никто'))],onChanged:busy?null:(v)=>action('/privacy','PUT',body:{...privacy!,key:v})));
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Конфиденциальность и устройства'),actions:[IconButton(onPressed:busy?null:reload,icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(16),children:[
 if(busy)const LinearProgressIndicator(),
 if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
 if(privacy!=null)...[
 Text('Конфиденциальность',style:Theme.of(context).textTheme.titleLarge),
 choice('Фотографии профиля','avatar_visibility'),choice('О себе','bio_visibility'),choice('Входящие сообщения','message_permission'),
 const Text('Настройки применяются сервером. Профили пока доступны только участникам чатов.'),
 ],
 const Divider(),Text('Чёрный список',style:Theme.of(context).textTheme.titleLarge),
 ListTile(leading:const Icon(Icons.block),title:const Text('Заблокировать пользователя'),onTap:busy?null:blockUser),
 for(final b in blocked)ListTile(title:Text('@${b['username']}'),trailing:IconButton(onPressed:busy?null:()=>action('/privacy/blocked/${b['id']}','DELETE'),icon:const Icon(Icons.remove_circle_outline))),
 const Divider(),Text('Устройства и сеансы',style:Theme.of(context).textTheme.titleLarge),
 for(final s in sessions)ListTile(leading:const Icon(Icons.devices),title:Text(s['current']==true?'Это устройство':s['device_name'].toString()),subtitle:Text('Вход: ${s['created_at']}'),trailing:s['current']==true?const Icon(Icons.check_circle_outline):IconButton(onPressed:busy?null:()=>action('/sessions/${s['id']}','DELETE',confirm:true),icon:const Icon(Icons.logout))),
 TextButton(onPressed:busy?null:()=>action('/sessions/others','DELETE',confirm:true),child:const Text('Завершить все другие сеансы')),
 if(widget.prefs?.experimental==true)Card(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Padding(padding:const EdgeInsets.all(16),child:Text('Экспериментальные настройки',style:TextStyle(color:Theme.of(context).colorScheme.primary))),for(final e in const {'video':'Видеосообщения','voice':'Голосовые сообщения','header':'Панель заголовка'}.entries)ListTile(title:Text(e.value),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ExperimentalSettings(prefs:widget.prefs!,section:e.key))))])), 
 ]));
}
