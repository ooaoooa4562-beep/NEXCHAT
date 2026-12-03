import 'dart:async';
import 'e2ee.dart';
import 'package:cryptography/cryptography.dart';
import 'telegram_account.dart';
import 'account_settings.dart';
import 'chat_preferences.dart';
import 'privacy_settings.dart';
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
 late final ChatPrefs prefs;
 late final NexE2ee e2ee;
 Future<String>? publishing;
 Future<String> publishIdentity()=>publishing ??= _publishIdentity().whenComplete(()=>publishing=null);
 Future<String> _publishIdentity() async {
 final key=await e2ee.publicKey(await e2ee.identity());
 final r=await http.put(Uri.parse('$base/keys/me'),headers:headers,body:jsonEncode({'key':key})).timeout(const Duration(seconds:30));
 if(r.statusCode!=200)throw StateError('Не удалось зарегистрировать ключ устройства (${r.statusCode})');
 return key;
 }
 String folder='Все чаты';
 void preferenceChanged(){if(!mounted)return;timer?.cancel();timer=Timer.periodic(Duration(seconds:prefs.saver?30:10),(_)=>refresh());setState((){});}
 Map<String,String> get headers=>{'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'};
 @override void initState(){super.initState();e2ee=NexE2ee(widget.profile['id'].toString());publishIdentity().then<void>((_) {},onError:(Object e){});prefs=ChatPrefs(widget.profile['id'].toString());prefs.addListener(preferenceChanged);prefs.load().catchError((Object e){});refresh();preferenceChanged();}
 @override void dispose(){timer?.cancel();prefs.removeListener(preferenceChanged);prefs.dispose();super.dispose();}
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
 void open(Map<String,dynamic> chat){if(MediaQuery.sizeOf(context).width>=720){setState(()=>selected=chat);}else{Navigator.push(context,MaterialPageRoute(builder:(_)=>LiveChat(e2ee:e2ee,publishIdentity:publishIdentity,prefs:prefs,chat:chat,token:widget.token,uid:widget.profile['id'].toString())));}}
 Future<void> settings() async {final updated=await Navigator.push<Map<String,dynamic>>(context,MaterialPageRoute(builder:(_)=>AccountSettings(profile:widget.profile,token:widget.token,base:base,prefs:prefs,chats:chats,toggleTheme:widget.toggle)));if(updated!=null&&mounted)setState(()=>widget.profile.addAll(updated));}
 Widget list(){
 final tabs=['Все чаты',...prefs.folders.keys,'Архив'];
 if(!tabs.contains(folder))folder='Все чаты';
 final shown=chats.where((c){final id=c['id'].toString();return folder=='Архив'?prefs.archived.contains(id):!prefs.archived.contains(id)&&(folder=='Все чаты'||(prefs.folders[folder]?.contains(id)??false));}).toList();
 shown.sort((a,b)=>(prefs.pinned.contains(b['id'].toString())?1:0).compareTo(prefs.pinned.contains(a['id'].toString())?1:0));
 return Column(children:[
 SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[for(final t in tabs)Padding(padding:const EdgeInsets.all(4),child:ChoiceChip(label:Text(t),selected:folder==t,onSelected:(_)=>setState(()=>folder=t)))])),
 if(error!=null)TextButton(onPressed:refresh,child:Text(error!)),
 Expanded(child:RefreshIndicator(onRefresh:refresh,child:ListView(physics:const AlwaysScrollableScrollPhysics(),children:[for(final c in shown)Dismissible(key:ValueKey(c['id']),direction:DismissDirection.endToStart,confirmDismiss:(_)async{prefs.applySwipe(c['id'].toString());return false;},background:Container(color:prefs.accent,alignment:Alignment.centerRight,padding:const EdgeInsets.all(16),child:Icon(prefs.swipe=='archive'?Icons.archive:Icons.push_pin,color:Colors.white)),child:ListTile(leading:CircleAvatar(backgroundImage:c['avatar']==null?null:MemoryImage(base64Decode(c['avatar'] as String)),child:c['avatar']==null?const Icon(Icons.person):null),title:Text(c['title'].toString()),subtitle:Text('@${c['username']??''}${prefs.three?"\n${c['bio']??'Личный чат'}":''}',maxLines:prefs.three?2:1,overflow:TextOverflow.ellipsis),isThreeLine:prefs.three,trailing:prefs.pinned.contains(c['id'].toString())?const Icon(Icons.push_pin,size:16):null,onTap:()=>open(Map<String,dynamic>.from(c))))])))
 ]);
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:PopupMenuButton<bool>(onSelected:(v)=>setState(()=>telegram=v),itemBuilder:(_)=>const [PopupMenuItem(value:false,child:Text('NEX аккаунт')),PopupMenuItem(value:true,child:Text('Telegram аккаунт'))],child:Row(mainAxisSize:MainAxisSize.min,children:[Text(telegram?'Telegram':'NEXCHAT'),const Icon(Icons.arrow_drop_down)])),actions:[if(!telegram)IconButton(onPressed:settings,icon:const Icon(Icons.settings)),IconButton(onPressed:widget.toggle,icon:const Icon(Icons.brightness_6)),IconButton(onPressed:widget.logout,icon:const Icon(Icons.logout))]),body:telegram?const TelegramAccount():MediaQuery.sizeOf(context).width>=720?Row(children:[SizedBox(width:320,child:list()),const VerticalDivider(width:1),Expanded(child:selected==null?const Center(child:Text('Выберите чат')):LiveChat(e2ee:e2ee,publishIdentity:publishIdentity,prefs:prefs,key:ValueKey(selected!['id']),chat:selected!,token:widget.token,uid:widget.profile['id'].toString(),embedded:true))]):list(),floatingActionButton:telegram?null:FloatingActionButton(onPressed:add,child:const Icon(Icons.edit)));
}
class LiveChat extends StatefulWidget{
 final NexE2ee e2ee;final Future<String> Function() publishIdentity;
 final ChatPrefs prefs;final Map<String,dynamic> chat;final String token,uid;final bool embedded;
 const LiveChat({super.key,required this.e2ee,required this.publishIdentity,required this.prefs,required this.chat,required this.token,required this.uid,this.embedded=false});
 @override State<LiveChat> createState()=>_LiveChatState();
}
class _LiveChatState extends State<LiveChat>{
 final input=TextEditingController();
 List<Map<String,dynamic>> messages=[];
 WebSocket? socket;
 Timer? retry;
 bool connected=false,sending=false,preparing=false,disposed=false;
 SecretKey? chatKey;
 String? safetyCode,peerId,peerKey,keyError;
 int generation=0,historyVersion=0;
 String get chatId=>widget.chat['id'].toString();
 String get path=>'/chats/$chatId';
 Map<String,String> get headers=>{'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'};
 @override void initState(){super.initState();prepare();}
 Future<void> prepare() async {
 if(preparing||disposed)return;
 setState((){preparing=true;keyError=null;chatKey=null;safetyCode=null;peerId=null;peerKey=null;connected=false;messages=[];});
 generation++;retry?.cancel();final old=socket;socket=null;await old?.close();
 try{
  final own=await widget.publishIdentity();
  final r=await http.get(Uri.parse('$base$path/key'),headers:headers).timeout(const Duration(seconds:30));
  if(r.statusCode!=200)throw StateError(r.statusCode==409?'Собеседник ещё не зарегистрировал ключ. Повторите позже.':'Не удалось получить ключ собеседника');
  final data=jsonDecode(r.body) as Map;
  final id=data['user_id'] as String,key=data['key'] as String;
  if(id==widget.uid||base64Decode(key).length!=32||base64Encode(base64Decode(key))!=key)throw StateError('Некорректный ключ');
  final expected=widget.chat['peer_id']?.toString();
  if(expected!=null&&expected!=id)throw StateError('Участник чата изменился');
  final pinned=await widget.e2ee.pinned(id);
  if(pinned!=null&&pinned!=key)throw StateError('Ключ собеседника изменился. Отправка заблокирована.');
  final fingerprint=await widget.e2ee.fingerprint(chatId,id,own,key);
  final derived=pinned==key?await widget.e2ee.chatKey(await widget.e2ee.identity(),key,chatId):null;
  if(!mounted||disposed)return;
  setState((){peerId=id;peerKey=key;safetyCode=fingerprint;chatKey=derived;});
  if(derived!=null)connect();
 }catch(e){if(mounted&&!disposed)setState(()=>keyError=e.toString());}
 finally{if(mounted&&!disposed)setState(()=>preparing=false);}
 }
 Future<void> verify() async{
 if(preparing||disposed||peerId==null||peerKey==null||safetyCode==null)return;
 final id=peerId!,key=peerKey!,code=safetyCode!;
 final agreed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
 title:const Text('Проверка шифрования'),
 content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
 const Text('Сравните ВСЕ символы с кодом на устройстве собеседника лично или по независимому доверенному каналу. Не подтверждайте код, полученный в этом чате.'),
 const SizedBox(height:16),SelectableText(code,textAlign:TextAlign.center,style:const TextStyle(fontSize:19,fontFamily:'monospace')),
 const SizedBox(height:12),const Text('Подтвердите только если оба кода полностью совпадают.')
 ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Коды совпадают'))]));
 if(agreed!=true||!mounted||disposed||peerId!=id||peerKey!=key)return;
 try{await widget.e2ee.pin(id,key);await prepare();}
 catch(e){if(mounted&&!disposed)setState(()=>keyError=e.toString());}
 }
 Future<void> connect() async{
 if(disposed||chatKey==null)return;
 final attempt=++generation;
 try{
  final uri=Uri.parse('$base/ws$path');
  if(uri.scheme!='https')throw StateError('HTTPS required');
  final ws=await WebSocket.connect(uri.replace(scheme:'wss').toString()).timeout(const Duration(seconds:30));
  if(!mounted||disposed||attempt!=generation){await ws.close();return;}
  socket=ws;ws.add(jsonEncode({'token':widget.token}));
  ws.listen((event)=>receive(event,attempt),onDone:()=>reconnect(attempt),onError:(_)=>reconnect(attempt),cancelOnError:true);
 }catch(_){reconnect(attempt);}
 }
 Future<void> receive(dynamic event,int attempt) async{
 final version=++historyVersion,key=chatKey;
 if(key==null||disposed||attempt!=generation)return;
 try{
 final rows=jsonDecode(event as String) as List;
 final clear=<Map<String,dynamic>>[];
 final nonces=<String>{};
 for(final item in rows){
  final m=Map<String,dynamic>.from(item as Map);
  final sender=m['sender_id'].toString();
  String label='Сообщение не прошло проверку шифрования';
  try{
    if(m['body']==null){label='Старое сообщение без подтверждённого E2EE';}
    else if(sender==widget.uid||sender==peerId){
      final envelope=m['body'] as String;
      final nonce=(jsonDecode(envelope) as Map)['n'] as String;
      if(nonces.add(nonce))label=await widget.e2ee.decrypt(envelope,key,chatId,sender);
    }
  }catch(_){}
  clear.add({...m,'body':label});
 }
 if(mounted&&!disposed&&attempt==generation&&version==historyVersion)setState((){messages=clear;connected=true;});
 }catch(_){if(mounted&&!disposed&&attempt==generation)setState(()=>connected=false);}
 }
 void reconnect(int attempt){
 if(!mounted||disposed||attempt!=generation||chatKey==null)return;
 setState(()=>connected=false);retry?.cancel();retry=Timer(const Duration(seconds:5),connect);
 }
 Future<void> send() async{
 final body=input.text.trim(),key=chatKey;
 if(body.isEmpty||sending||key==null||disposed)return;
 if(utf8.encode(body).length>7000){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Сообщение слишком длинное')));return;}
 setState(()=>sending=true);
 try{
  final envelope=await widget.e2ee.encrypt(body,key,chatId,widget.uid);
  if(disposed||chatKey!=key)return;
  final r=await http.post(Uri.parse('$base$path/messages'),headers:headers,body:jsonEncode({'body':envelope})).timeout(const Duration(seconds:30));
  if(r.statusCode!=201)throw Exception();
  if(mounted&&!disposed&&input.text.trim()==body)input.clear();
 }catch(_){if(mounted&&!disposed)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Зашифрованное сообщение не отправлено')));}
 finally{if(mounted&&!disposed)setState(()=>sending=false);}
 }
 @override void dispose(){disposed=true;generation++;retry?.cancel();socket?.close();input.dispose();chatKey=null;messages.clear();super.dispose();}
 @override Widget build(BuildContext context){
 final bar=AppBar(automaticallyImplyLeading:!widget.embedded,title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(widget.chat['title'].toString()),Text(chatKey==null?'Ключи не подтверждены':connected?'E2EE · ключ подтверждён':'E2EE · подключение…',style:const TextStyle(fontSize:12))]),actions:[if(safetyCode!=null)IconButton(onPressed:verify,tooltip:'Код безопасности',icon:Icon(chatKey==null?Icons.lock_open:Icons.lock))]);
 final Widget body;
 if(chatKey==null){
 body=Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
 const Icon(Icons.lock_outline,size:56),
 if(preparing)const CircularProgressIndicator(),
 Text(keyError??'Для переписки необходимо подтвердить ключ собеседника.',textAlign:TextAlign.center),
 if(safetyCode!=null)FilledButton(onPressed:preparing?null:verify,child:const Text('Сравнить код безопасности')),
 TextButton(onPressed:preparing?null:prepare,child:const Text('Обновить ключи'))
 ])));
 }else{
 body=Container(decoration:widget.prefs.background(),child:Column(children:[
 Expanded(child:ListView(reverse:true,padding:const EdgeInsets.all(16),children:[
 for(final m in messages.reversed)Align(alignment:m['sender_id']==widget.uid?Alignment.centerRight:Alignment.centerLeft,child:Container(constraints:const BoxConstraints(maxWidth:420),margin:const EdgeInsets.all(4),padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:m['sender_id']==widget.uid?widget.prefs.accent:const Color(0xff263747),borderRadius:BorderRadius.circular(widget.prefs.radius)),child:Text(m['body'].toString(),style:TextStyle(color:Colors.white,fontSize:widget.prefs.size))))
 ])),
 SafeArea(top:false,child:Material(child:Row(children:[Expanded(child:TextField(controller:input,maxLength:7000,decoration:const InputDecoration(hintText:'Зашифрованное сообщение',counterText:''),onSubmitted:(_)=>send())),IconButton(onPressed:sending?null:send,icon:const Icon(Icons.send))])))
 ]));
 }
 return widget.embedded?Column(children:[bar,Expanded(child:body)]):Scaffold(appBar:bar,body:body);
 }
}
