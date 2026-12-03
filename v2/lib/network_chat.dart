import 'dart:async';
import 'telegram_account.dart';
import 'account_settings.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
const base=String.fromEnvironment('API_URL',defaultValue:'https://nexchat-api-wxqg.onrender.com');
class NetworkHome extends StatefulWidget {
 final Map<String,dynamic> profile; final String token; final Future<void> Function() logout; final VoidCallback toggle;
 const NetworkHome({super.key,required this.profile,required this.token,required this.logout,required this.toggle});
 @override State<NetworkHome> createState()=>_NetworkHomeState();
}
class _NetworkHomeState extends State<NetworkHome>{
 List<dynamic> chats=[]; Map<String,dynamic>? selected; String? error; Timer? timer;
 bool loading=false, telegram=false;
 Map<String,String> get headers=>{'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'};
 @override void initState(){super.initState();refresh();timer=Timer.periodic(const Duration(seconds:10),(_)=>refresh());}
 @override void dispose(){timer?.cancel();super.dispose();}
 Future<void> refresh() async {
 if(loading)return;loading=true;
 try{final r=await http.get(Uri.parse('$base/chats'),headers:headers).timeout(const Duration(seconds:30));if(r.statusCode!=200)throw Exception();if(mounted)setState((){chats=jsonDecode(r.body) as List;error=null;});}catch(_){if(mounted)setState(()=>error='Не удалось загрузить чаты');}finally{loading=false;}
 }
 Future<void> add() async {
 String name='';
 final result=await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:const Text('Новый чат'),content:TextField(autofocus:true,onChanged:(v)=>name=v,decoration:const InputDecoration(hintText:'@username')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,name.trim().replaceFirst(RegExp(r'^@'),'')),child:const Text('Открыть'))]));
 if(result==null||result.isEmpty)return;
 try{final r=await http.post(Uri.parse('$base/chats'),headers:headers,body:jsonEncode({'username':result})).timeout(const Duration(seconds:30));if(r.statusCode!=200)throw Exception();await refresh();if(mounted)open({'id':jsonDecode(r.body)['id'],'title':result});}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось создать чат. Проверьте имя пользователя.')));}
 }
 void open(Map<String,dynamic> chat){if(MediaQuery.sizeOf(context).width>=720){setState(()=>selected=chat);}else{Navigator.push(context,MaterialPageRoute(builder:(_)=>LiveChat(chat:chat,token:widget.token,uid:widget.profile['id'].toString())));}}
 Future<void> settings() async {final updated=await Navigator.push<Map<String,dynamic>>(context,MaterialPageRoute(builder:(_)=>AccountSettings(profile:widget.profile,token:widget.token,base:base)));if(updated!=null&&mounted)setState(()=>widget.profile.addAll(updated));}
 Widget list()=>Column(children:[if(error!=null)TextButton(onPressed:refresh,child:Text(error!)),Expanded(child:RefreshIndicator(onRefresh:refresh,child:ListView(children:[for(final c in chats)ListTile(leading:CircleAvatar(backgroundImage:c['avatar']==null?null:MemoryImage(base64Decode(c['avatar'] as String)),child:c['avatar']==null?const Icon(Icons.person):null),title:Text(c['title'].toString()),subtitle:c['username']==null?null:Text('@'+c['username'].toString()),onTap:()=>open(Map<String,dynamic>.from(c)))])))]);
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:PopupMenuButton<bool>(onSelected:(v)=>setState(()=>telegram=v),itemBuilder:(_)=>const [PopupMenuItem(value:false,child:Text('NEX аккаунт')),PopupMenuItem(value:true,child:Text('Telegram аккаунт'))],child:Row(mainAxisSize:MainAxisSize.min,children:[Text(telegram?'Telegram':'NEXCHAT'),const Icon(Icons.arrow_drop_down)])),actions:[if(!telegram)IconButton(onPressed:settings,icon:const Icon(Icons.settings)),IconButton(onPressed:widget.toggle,icon:const Icon(Icons.brightness_6)),IconButton(onPressed:widget.logout,icon:const Icon(Icons.logout))]),body:telegram?const TelegramAccount():MediaQuery.sizeOf(context).width>=720?Row(children:[SizedBox(width:320,child:list()),const VerticalDivider(width:1),Expanded(child:selected==null?const Center(child:Text('Выберите чат')):LiveChat(key:ValueKey(selected!['id']),chat:selected!,token:widget.token,uid:widget.profile['id'].toString(),embedded:true))]):list(),floatingActionButton:telegram?null:FloatingActionButton(onPressed:add,child:const Icon(Icons.edit)));
}
class LiveChat extends StatefulWidget{
 final Map<String,dynamic> chat;final String token,uid;final bool embedded;
 const LiveChat({super.key,required this.chat,required this.token,required this.uid,this.embedded=false});
 @override State<LiveChat> createState()=>_LiveChatState();
}
class _LiveChatState extends State<LiveChat>{
 final input=TextEditingController(); List<dynamic> messages=[]; WebSocket? socket; Timer? retry; bool connected=false,sending=false;
 String get path=>'/chats/${widget.chat['id']}';
 @override void initState(){super.initState();connect();}
 Future<void> connect() async {
 try{final uri=Uri.parse('$base/ws$path');final ws=await WebSocket.connect(uri.replace(scheme:uri.scheme=='https'?'wss':'ws').toString()).timeout(const Duration(seconds:30));if(!mounted){await ws.close();return;}socket=ws;ws.add(jsonEncode({'token':widget.token}));ws.listen((event){if(mounted)setState((){messages=jsonDecode(event as String) as List;connected=true;});},onDone:reconnect,onError:(_)=>reconnect(),cancelOnError:true);}catch(_){reconnect();}
 }
 void reconnect(){if(!mounted)return;setState(()=>connected=false);retry?.cancel();retry=Timer(const Duration(seconds:3),connect);}
 Future<void> send() async{
 final body=input.text.trim();if(body.isEmpty||sending)return;setState(()=>sending=true);
 try{final r=await http.post(Uri.parse('$base$path/messages'),headers:{'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'},body:jsonEncode({'body':body})).timeout(const Duration(seconds:30));if(r.statusCode!=201)throw Exception();if(mounted&&input.text.trim()==body)input.clear();}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Отправка не подтверждена')));}finally{if(mounted)setState(()=>sending=false);}
 }
 @override void dispose(){retry?.cancel();socket?.close();input.dispose();super.dispose();}
 @override Widget build(BuildContext context){
 final bar=AppBar(automaticallyImplyLeading:!widget.embedded,title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(widget.chat['title'].toString()),Text(connected?'Подключено':'Подключение…',style:const TextStyle(fontSize:12))]));
 final body=Column(children:[Expanded(child:ListView(reverse:true,padding:const EdgeInsets.all(16),children:[for(final m in messages.reversed)Align(alignment:m['sender_id']==widget.uid?Alignment.centerRight:Alignment.centerLeft,child:Container(constraints:const BoxConstraints(maxWidth:420),margin:const EdgeInsets.all(4),padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:m['sender_id']==widget.uid?Theme.of(context).colorScheme.primaryContainer:Theme.of(context).colorScheme.secondaryContainer,borderRadius:BorderRadius.circular(16)),child:Text(m['body'].toString())))])),SafeArea(top:false,child:Row(children:[Expanded(child:TextField(controller:input,maxLength:10000,decoration:const InputDecoration(hintText:'Сообщение',counterText:''),onSubmitted:(_)=>send())),IconButton(onPressed:sending?null:send,icon:const Icon(Icons.send))]))]);
 return widget.embedded?Column(children:[bar,Expanded(child:body)]):Scaffold(appBar:bar,body:body);
 }
}
