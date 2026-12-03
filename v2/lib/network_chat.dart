import 'dart:async';
import 'e2ee.dart';
import 'multi_e2ee.dart';
import 'device_settings.dart';
import 'telegram_account.dart';
import 'account_settings.dart';
import 'chat_preferences.dart';
import 'conversation_tools.dart';
import 'attachments.dart';
import 'contact_profile.dart';
import 'profile_music.dart';
import 'message_capture.dart';
import 'premium.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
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
 late final MultiE2ee multi;
 Future<void> registerDevice() async {await multi.register('NEXCHAT / ${Platform.operatingSystem}');}
 Future<void> deviceSettings() async {await Navigator.push(context,MaterialPageRoute(builder:(_)=>DeviceSettings(multi:multi)));if(mounted)setState(()=>selected=null);}
 String folder='Все чаты';
 void preferenceChanged(){if(!mounted)return;timer?.cancel();timer=Timer.periodic(Duration(seconds:prefs.saver?30:10),(_)=>refresh());setState((){});}
 Map<String,String> get headers=>{'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'};
 @override void initState(){super.initState();e2ee=NexE2ee(widget.profile['id'].toString());multi=MultiE2ee(e2ee,base,widget.token);registerDevice().catchError((Object e){});prefs=ChatPrefs(widget.profile['id'].toString());prefs.addListener(preferenceChanged);prefs.load().catchError((Object e){});refresh();preferenceChanged();}
 @override void dispose(){timer?.cancel();prefs.removeListener(preferenceChanged);prefs.dispose();super.dispose();}
 Future<void> refresh() async {
 if(loading)return;loading=true;
 try{final r=await http.get(Uri.parse('$base/chats'),headers:headers).timeout(const Duration(seconds:30));if(r.statusCode!=200)throw Exception();if(mounted)setState((){chats=jsonDecode(r.body) as List;error=null;prefs.recordDiagnostic('chats.ok');});if(mounted){try{await refreshPremium(prefs,base,widget.token);}catch(_){if(mounted)prefs.updatePremium(null);}}}catch(_){if(mounted)setState((){error='Не удалось загрузить чаты';prefs.recordDiagnostic('chats.error');});}finally{loading=false;}
 }
 Future<void> add() async {
 String name='';
 final result=await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:const Text('Новый чат'),content:TextField(autofocus:true,onChanged:(v)=>name=v,decoration:const InputDecoration(hintText:'@username')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,name.trim().replaceFirst(RegExp(r'^@'),'')),child:const Text('Открыть'))]));
 if(result==null||result.isEmpty)return;
 try{final r=await http.post(Uri.parse('$base/chats'),headers:headers,body:jsonEncode({'username':result})).timeout(const Duration(seconds:30));if(r.statusCode!=200)throw Exception();await refresh();if(mounted)open({'id':jsonDecode(r.body)['id'],'title':result});}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось создать чат. Проверьте имя пользователя.')));}
 }
 void open(Map<String,dynamic> chat){if(MediaQuery.sizeOf(context).width>=720){setState(()=>selected=chat);}else{Navigator.push(context,MaterialPageRoute(builder:(_)=>LiveChat(multi:multi,prefs:prefs,chat:chat,token:widget.token,uid:widget.profile['id'].toString())));}}
 Future<void> debugReload() async {while(loading){await Future<void>.delayed(const Duration(milliseconds:100));if(!mounted)return;}await refresh();if(error!=null)throw StateError('Refresh failed');}
 Future<void> debugClear() async {if(!mounted)return;setState((){chats=[];selected=null;});await debugReload();}
 Future<void> settings() async {final updated=await Navigator.push<Map<String,dynamic>>(context,MaterialPageRoute(builder:(_)=>AccountSettings(profile:widget.profile,token:widget.token,base:base,prefs:prefs,chats:chats,toggleTheme:widget.toggle,reloadChats:debugReload,clearChats:debugClear,addContact:add)));if(updated!=null&&mounted)setState(()=>widget.profile.addAll(updated));}
 Widget list(){
 final tabs=['Все чаты',...prefs.folders.keys,'Архив'];
 if(!tabs.contains(folder))folder='Все чаты';
 final shown=chats.where((c){final id=c['id'].toString();return folder=='Архив'?prefs.archived.contains(id):!prefs.archived.contains(id)&&(folder=='Все чаты'||(prefs.folders[folder]?.contains(id)??false));}).toList();
 shown.sort((a,b)=>(prefs.pinned.contains(b['id'].toString())?1:0).compareTo(prefs.pinned.contains(a['id'].toString())?1:0));
 return Column(children:[
 SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[for(final t in tabs)Padding(padding:const EdgeInsets.all(4),child:ChoiceChip(label:Text(t),selected:folder==t,onSelected:(_)=>setState(()=>folder=t)))])),
 if(error!=null)TextButton(onPressed:refresh,child:Text(error!)),
 Expanded(child:RefreshIndicator(onRefresh:refresh,child:ListView(physics:const AlwaysScrollableScrollPhysics(),children:[for(final c in shown)Dismissible(key:ValueKey(c['id']),direction:DismissDirection.endToStart,confirmDismiss:(_)async{prefs.applySwipe(c['id'].toString());return false;},background:Container(color:prefs.accent,alignment:Alignment.centerRight,padding:const EdgeInsets.all(16),child:Icon(prefs.swipe=='archive'?Icons.archive:Icons.push_pin,color:Colors.white)),child:ListTile(dense:prefs.compact,visualDensity:prefs.compact?VisualDensity.compact:VisualDensity.standard,leading:CircleAvatar(backgroundImage:c['avatar']==null?null:MemoryImage(base64Decode(c['avatar'] as String)),child:c['avatar']==null?const Icon(Icons.person):null),title:Text(c['title'].toString(),style:prefs.bold?const TextStyle(fontWeight:FontWeight.bold):null),subtitle:Text('@${c['username']??''}${prefs.three?"\n${c['bio']??'Личный чат'}":''}',maxLines:prefs.three?2:1,overflow:TextOverflow.ellipsis),isThreeLine:prefs.three,trailing:prefs.pinned.contains(c['id'].toString())?const Icon(Icons.push_pin,size:16):null,onTap:()=>open(Map<String,dynamic>.from(c))))])))
 ]);
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:PopupMenuButton<bool>(onSelected:(v)=>setState(()=>telegram=v),itemBuilder:(_)=>const [PopupMenuItem(value:false,child:Text('NEX аккаунт')),PopupMenuItem(value:true,child:Text('Telegram аккаунт'))],child:Row(mainAxisSize:MainAxisSize.min,children:[Text(telegram?'Telegram':'NEXCHAT'),const Icon(Icons.arrow_drop_down)])),actions:[if(!telegram)IconButton(onPressed:deviceSettings,tooltip:'Доверенные устройства',icon:const Icon(Icons.devices)),if(!telegram)IconButton(onPressed:settings,icon:const Icon(Icons.settings)),IconButton(onPressed:widget.toggle,icon:const Icon(Icons.brightness_6)),IconButton(onPressed:widget.logout,icon:const Icon(Icons.logout))]),body:Stack(children:[Positioned.fill(child:telegram?const TelegramAccount():MediaQuery.sizeOf(context).width>=720?Row(children:[SizedBox(width:320,child:list()),const VerticalDivider(width:1),Expanded(child:selected==null?const Center(child:Text('Выберите чат')):LiveChat(multi:multi,prefs:prefs,key:ValueKey(selected!['id']),chat:selected!,token:widget.token,uid:widget.profile['id'].toString(),embedded:true))]):list()),if(prefs.frameMetrics)Positioned(left:0,right:0,top:0,child:IgnorePointer(child:PerformanceOverlay.allEnabled()))]),floatingActionButton:telegram?null:FloatingActionButton(onPressed:add,child:const Icon(Icons.edit)));
}
class LiveChat extends StatefulWidget{
 final MultiE2ee multi;
 final ChatPrefs prefs;final Map<String,dynamic> chat;final String token,uid;final bool embedded;
 const LiveChat({super.key,required this.multi,required this.prefs,required this.chat,required this.token,required this.uid,this.embedded=false});
 @override State<LiveChat> createState()=>_LiveChatState();
}
class _LiveChatState extends State<LiveChat>{
 final input=TextEditingController();
 late final ChatDraft draft;
 HttpClient? transfer;
 double? progress;
 bool draftReady=false;
 Timer? draftTimer;
 bool draftDirty=false;
 Future<void> restoreDraft() async {
   try {
     final text=await draft.load();
     if(!mounted)return;
     input.text=text;
     input.addListener(onDraftChanged);
     setState(()=>draftReady=true);
   } catch (_) {
     if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось открыть черновик')));
   }
 }
 void onDraftChanged(){
   draftDirty=true;
   draftTimer?.cancel();
   draftTimer=Timer(const Duration(milliseconds:250),persistDraft);
 }
 void persistDraft(){
   draftTimer?.cancel();
   if(!draftDirty)return;
   draftDirty=false;
   draft.save(input.text).catchError((Object e){
     if(mounted && !disposed){
       draftDirty=true;
       ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось сохранить черновик')));
     }
   });
 }
 List<Map<String,dynamic>> messages=[];
 WebSocket? socket;
 Timer? retry;
 bool connected=false,sending=false,preparing=false,disposed=false;
 List<Map<String,dynamic>>? verifiedRoster,candidateRoster;
 String? safetyCode,keyError;
 int generation=0,historyVersion=0;
 String? lastIncoming;
 bool replyBaseline=false,replyBusy=false;
 Future<void> maybeReply(List<Map<String,dynamic>> rows) async {
  if(rows.isEmpty)return;
  final m=rows.last,id=m['id'].toString();
  if(!replyBaseline){replyBaseline=true;lastIncoming=id;return;}
  if(lastIncoming==id)return;
  lastIncoming=id;
  if(replyBusy||sending||disposed||!mounted||!widget.prefs.premium||!widget.prefs.autoReply||m['verified']!=true||m['sender_id']==widget.uid||m['file']!=null||m['body'].toString().startsWith('[Автоответ]')||WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed||ModalRoute.of(context)?.isCurrent!=true)return;
  final roster=verifiedRoster;if(roster==null)return;
  final text='[Автоответ] '+widget.prefs.autoReplyText.trim();
  if(utf8.encode(text).length>600)return;
  replyBusy=true;
  try{
   final fresh=await widget.multi.roster(chatId);
   if(!await widget.multi.trusted(chatId,fresh))return;
   final envelope=await widget.multi.encrypt(text,chatId,fresh);
   if(!mounted||disposed||verifiedRoster!=roster||!widget.prefs.premium||!widget.prefs.autoReply||WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed||ModalRoute.of(context)?.isCurrent!=true)return;
   final r=await http.post(Uri.parse('$base$path/premium/auto-reply'),headers:headers,body:jsonEncode({'message_id':id})).timeout(const Duration(seconds:15));
   if(r.statusCode!=200||(jsonDecode(r.body) as Map)['claimed']!=true)return;
   if(!mounted||disposed||!widget.prefs.autoReply||!widget.prefs.premium||verifiedRoster!=roster||WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed||ModalRoute.of(context)?.isCurrent!=true)return;
   await http.post(Uri.parse('$base$path/messages'),headers:headers,body:jsonEncode({'body':envelope})).timeout(const Duration(seconds:30));
  }catch(_){}finally{replyBusy=false;}
 }
 Future<void> chooseEmoji() async {
  if(!widget.prefs.premium)return;
  final emoji=await showModalBottomSheet<String>(context:context,builder:(c)=>SafeArea(child:Padding(padding:const EdgeInsets.all(20),child:Wrap(spacing:8,runSpacing:8,children:[for(final e in premiumEmoji)TextButton(onPressed:()=>Navigator.pop(c,e),child:Text(e,style:const TextStyle(fontSize:30)))]))));
  if(emoji==null||!mounted||!widget.prefs.premium)return;
  final sel=input.selection,old=input.text;
  final start=sel.isValid?sel.start:old.length,end=sel.isValid?sel.end:old.length;
  final next=old.replaceRange(start,end,emoji);
  if(utf8.encode(next).length<=widget.prefs.textLimit)input.value=TextEditingValue(text:next,selection:TextSelection.collapsed(offset:start+emoji.length));
 }
 String get chatId=>widget.chat['id'].toString();
 String get path=>'/chats/$chatId';
 Map<String,String> get headers=>{'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'};
 @override void initState(){super.initState();draft=ChatDraft(widget.uid,chatId);restoreDraft();prepare();}
 Future<void> prepare() async {
 if(preparing||disposed)return;
 setState((){preparing=true;keyError=null;verifiedRoster=null;candidateRoster=null;safetyCode=null;connected=false;messages=[];});
 replyBaseline=false;generation++;retry?.cancel();final old=socket;socket=null;
 try{
  await old?.close();
  final device=await widget.multi.register('NEXCHAT / ${Platform.operatingSystem}');
  if(device['state']!='active')throw StateError('Подтвердите это устройство в разделе доверенных устройств на старом устройстве.');
  final roster=await widget.multi.roster(chatId);
  final expected=widget.chat['peer_id']?.toString();
  if(expected!=null&&roster.any((d)=>d['user_id']!=widget.uid&&d['user_id']!=expected))throw StateError('Участник изменился');
  final fingerprint=await widget.multi.fingerprint(chatId,roster);
  final trusted=await widget.multi.trusted(chatId,roster);
  if(!mounted||disposed)return;
  setState((){candidateRoster=roster;safetyCode=fingerprint;verifiedRoster=trusted?roster:null;});
  if(trusted)connect();
 }catch(e){if(mounted&&!disposed)setState(()=>keyError=e.toString());}
 finally{if(mounted&&!disposed)setState(()=>preparing=false);}
 }
 Future<void> verify() async{
 if(preparing||disposed||candidateRoster==null||safetyCode==null)return;
 final roster=candidateRoster!,code=safetyCode!;
 final agreed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
 title:const Text('Проверка устройств переписки'),
 content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
 Text('Ваших устройств: ${roster.where((d)=>d['user_id']==widget.uid).length}. У собеседника: ${roster.where((d)=>d['user_id']!=widget.uid).length}. Проверьте количество и полный код лично с собеседником. После добавления или отзыва устройства код изменится.'),
 for(final d in roster)FutureBuilder<String>(future:widget.multi.deviceCode(d),builder:(context,snapshot)=>ListTile(dense:true,title:Text(d['user_id']==widget.uid?'Ваше устройство':'Устройство собеседника'),subtitle:SelectableText(snapshot.data??'Проверка ключа…'))),
 const SizedBox(height:16),SelectableText(code,textAlign:TextAlign.center,style:const TextStyle(fontSize:19,fontFamily:'monospace')),
 const SizedBox(height:12),const Text('Не подтверждайте код, полученный в этой переписке.')
 ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Коды совпадают'))]));
 if(agreed!=true||!mounted||disposed||candidateRoster!=roster)return;
 try{final fresh=await widget.multi.roster(chatId);if(await widget.multi.fingerprint(chatId,fresh)!=code)throw StateError('Состав устройств изменился');await widget.multi.trust(chatId,fresh);await prepare();}
 catch(e){if(mounted&&!disposed)setState(()=>keyError=e.toString());}
 }
 Future<void> connect() async{
 if(disposed||verifiedRoster==null)return;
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
 final version=++historyVersion,roster=verifiedRoster;
 if(roster==null||disposed||attempt!=generation)return;
 try{
 final rows=jsonDecode(event as String) as List;
 final clear=await decodePage(rows,roster);
 if(mounted&&!disposed&&attempt==generation&&version==historyVersion){setState((){messages=clear;connected=true;});unawaited(maybeReply(clear));}
 }catch(_){if(mounted&&!disposed&&attempt==generation)setState(()=>connected=false);}
 }
 Future<List<Map<String,dynamic>>> decodePage(List rows,List<Map<String,dynamic>> roster) async {
 final clear=<Map<String,dynamic>>[];
 final nonces=<String>{};
 for(final item in rows){
  final m=Map<String,dynamic>.from(item as Map);
  final sender=m['sender_id'].toString();
  bool verified=false;
  PrivateAttachment? file;
  String label='Сообщение не прошло проверку шифрования';
  try{
    if(m['body']==null){label='Старое сообщение без подтверждённого E2EE';}
    else {
      final envelope=m['body'] as String;
      final outer=jsonDecode(envelope) as Map;
      if(outer['v']!=2){label='Сообщение предыдущей версии E2EE';}
      else{
        final id=(jsonDecode(outer['payload'] as String) as Map)['id'] as String;
        if(!nonces.contains(id)){
          final clear=await widget.multi.decrypt(envelope,chatId,sender,roster);
          if(m['has_attachment']==true){
            file=PrivateAttachment.parse(clear);
            label=file.name;
          }else{
            label=clear;
          }
          nonces.add(id);
          verified=true;
        }
      }
    }
  }catch(_){}
  clear.add({...m,'body':label,'verified':verified,'file':file});
 }
 return clear;
 }
 Future<void> openContact() async {
   await Navigator.push(context,MaterialPageRoute(builder:(_)=>ContactProfile(
     api:ProfileApi(base,widget.token),chat:chatId,download:download,
     verify:safetyCode==null?null:verify,
     page:(before)async{
       final roster=verifiedRoster;
       if(roster==null||disposed)throw StateError('Подтвердите ключи переписки');
       final uri=Uri.parse('$base$path/messages').replace(queryParameters:{if(before!=null)'before':before});
       final r=await http.get(uri,headers:headers).timeout(const Duration(seconds:30));
       if(r.statusCode!=200||disposed||verifiedRoster!=roster)throw StateError('История недоступна');
       return decodePage(jsonDecode(r.body) as List,roster);
     }
   )));
 }
 Future<void> openHistory(HistoryView view) async {
   final roster=verifiedRoster;
   if(roster==null)return;
   await Navigator.push(context,MaterialPageRoute(builder:(_)=>ConversationHistory(
     view:view,
     page:(before) async {
       final uri=Uri.parse('$base$path/messages').replace(queryParameters:{
         if(before!=null)'before':before,
         if(view==HistoryView.saved)'saved':'true',
         if(view==HistoryView.pinned)'pinned':'true',
       });
       final r=await http.get(uri,headers:headers).timeout(const Duration(seconds:30));
       if(r.statusCode!=200 || disposed || verifiedRoster!=roster)throw StateError('История недоступна');
       return decodePage(jsonDecode(r.body) as List,roster);
     },
   )));
 }
 Future<void> attach(bool photo,{bool camera=false,String? capture}) async {
   if(sending || verifiedRoster==null)return;
   setState(()=>sending=true);
   final client=HttpClient()..connectionTimeout=const Duration(seconds:20);
   transfer=client;
   try {
     CapturedMessage? recorded;
     XFile? chosen;
     if(capture!=null){
       recorded=await Navigator.push<CapturedMessage>(context,MaterialPageRoute(builder:(_)=>MessageCapture(prefs:widget.prefs,video:capture=='video')));
       if(recorded==null||!mounted)return;
     }else if(photo){
       chosen=await ImagePicker().pickImage(source:camera?ImageSource.camera:ImageSource.gallery,maxWidth:1920,maxHeight:1920,imageQuality:80);
     }else{
       final pick=await FilePicker.platform.pickFiles(withData:false);
       if(pick!=null)chosen=pick.xFiles.single;
     }
     if(camera)widget.prefs.recordDiagnostic('camera.test');
     if(!mounted||(chosen==null&&recorded==null))return;
     if(chosen!=null&&await chosen.length()>maxAttachmentBytes)throw const FormatException('Лимит файла — 8 МиБ');
     final bytes=recorded?.bytes??await boundedRead(chosen!.openRead(),maxAttachmentBytes);
     final sealed=await PrivateAttachment.seal(recorded?.name??chosen!.name,bytes,chatId);
     final fresh=await widget.multi.roster(chatId);
     if(!await widget.multi.trusted(chatId,fresh)){await prepare();return;}
     final envelope=await widget.multi.encrypt(await sealed.file.descriptor(),chatId,fresh);
     if(!mounted||disposed)return;
     setState(()=>progress=0);
     await uploadEncryptedFile(client,Uri.parse('$base$path/attachments'),widget.token,envelope,sealed.ciphertext,
       (value){if(mounted)setState(()=>progress=value);}).timeout(const Duration(seconds:90));
   }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Вложение не отправлено. $e')));}
   finally{client.close(force:true);transfer=null;if(mounted)setState((){sending=false;progress=null;});}
 }
 Future<void> download(Map<String,dynamic> message) async {
   final file=message['file'] as PrivateAttachment?;
   if(file==null || sending)return;
   setState(()=>sending=true);
   final client=HttpClient()..connectionTimeout=const Duration(seconds:20);
   transfer=client;
   try{
     final uri=Uri.parse('$base$path/messages/${message['id']}/attachment');
     if(uri.scheme!='https')throw StateError('Требуется HTTPS');
     final request=await client.getUrl(uri);
     request.followRedirects=false;
     request.headers.set(HttpHeaders.authorizationHeader,'Bearer ${widget.token}');
     final response=await request.close().timeout(const Duration(seconds:30));
     if(response.statusCode!=200)throw StateError('Файл недоступен');
     final bytes=await boundedRead(response,file.size+28).timeout(const Duration(seconds:90));
     final clear=await file.open(bytes,chatId);
     if(!mounted)return;
     if(widget.prefs.premium&&Platform.isAndroid&&RegExp(r'\\.mp4
       await showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(_)=>RecordedPlayback(bytes:clear,video:isRecordedVideo(file.name)));
     }else{
       await FilePicker.platform.saveFile(dialogTitle:'Сохранить расшифрованный файл',fileName:file.name,bytes:clear);
     }
   }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось проверить или сохранить файл')));}
   finally{client.close(force:true);transfer=null;if(mounted)setState(()=>sending=false);}
 }
 Future<void> messageMenu(Map<String,dynamic> message) async {
   final own=message['sender_id']==widget.uid;
   final saved=message['saved']==true,pinned=message['pinned']==true;
   final action=await showModalBottomSheet<String>(context:context,builder:(c)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
     ListTile(leading:const Icon(Icons.bookmark_outline),title:Text(saved?'Убрать из избранного':'Добавить в избранное'),onTap:()=>Navigator.pop(c,saved?'unsave':'save')),
     ListTile(leading:const Icon(Icons.push_pin_outlined),title:Text(pinned?'Открепить':'Закрепить в чате'),onTap:()=>Navigator.pop(c,pinned?'unpin':'pin')),
     ListTile(leading:const Icon(Icons.visibility_off_outlined),title:const Text('Удалить у себя'),onTap:()=>Navigator.pop(c,'hide')),
     if(own)ListTile(leading:const Icon(Icons.delete_outline),title:const Text('Удалить у всех'),onTap:()=>Navigator.pop(c,'remove')),
   ])));
   if(action==null||!mounted)return;
   if(action=='hide'||action=='remove'){
     final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
       title:Text(action=='hide'?'Удалить у себя?':'Удалить у всех?'),
       content:Text(action=='hide'?'Сообщение исчезнет на ваших устройствах.':'Сообщение будет удалено из истории участников.'),
       actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))],
     ));
     if(confirmed!=true||!mounted)return;
   }
   try{
     final uri=Uri.parse('$base$path/messages/${message['id']}');
     final r=await http.put(uri,headers:headers,body:jsonEncode({'action':action})).timeout(const Duration(seconds:30));
     if(r.statusCode!=200)throw StateError('Действие недоступно');
     if(mounted && (action=='hide'||action=='remove'))setState(()=>messages.removeWhere((m)=>m['id']==message['id']));
   }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось изменить сообщение')));}
 }
 void reconnect(int attempt){
 if(!mounted||disposed||attempt!=generation||verifiedRoster==null)return;
 setState(()=>connected=false);retry?.cancel();retry=Timer(const Duration(seconds:5),connect);
 }
 Future<void> send() async{
 final body=input.text.trim(),roster=verifiedRoster;
 if(body.isEmpty||sending||roster==null||disposed)return;
 if(utf8.encode(body).length>widget.prefs.textLimit){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Сообщение слишком длинное')));return;}
 setState(()=>sending=true);
 try{
  final fresh=await widget.multi.roster(chatId);
  if(!await widget.multi.trusted(chatId,fresh)){await prepare();return;}
  final envelope=await widget.multi.encrypt(body,chatId,fresh);
  if(disposed||verifiedRoster!=roster)return;
  final r=await http.post(Uri.parse('$base$path/messages'),headers:headers,body:jsonEncode({'body':envelope})).timeout(const Duration(seconds:30));
  if(r.statusCode==409){await prepare();return;}
  if(r.statusCode!=201)throw Exception();
  if(mounted&&!disposed&&input.text.trim()==body){input.clear();persistDraft();}
 }catch(_){if(mounted&&!disposed)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Зашифрованное сообщение не отправлено')));}
 finally{if(mounted&&!disposed)setState(()=>sending=false);}
 }
 @override void dispose(){disposed=true;transfer?.close(force:true);persistDraft();generation++;retry?.cancel();socket?.close();input.dispose();verifiedRoster=null;messages.clear();super.dispose();}
 @override Widget build(BuildContext context){
 final bar=AppBar(automaticallyImplyLeading:!widget.embedded,title:InkWell(onTap:openContact,child:Row(children:[CircleAvatar(backgroundImage:widget.chat['avatar']==null?null:MemoryImage(base64Decode(widget.chat['avatar'] as String)),child:widget.chat['avatar']==null?const Icon(Icons.person):null),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(widget.chat['title'].toString(),maxLines:1,overflow:TextOverflow.ellipsis),Text(verifiedRoster==null?'Ключи не подтверждены':connected?'E2EE · ключ подтверждён':'E2EE · подключение…',style:const TextStyle(fontSize:12))]))])),actions:[if(verifiedRoster!=null)PopupMenuButton<HistoryView>(onSelected:openHistory,itemBuilder:(_)=>const [
 PopupMenuItem(value:HistoryView.search,child:Text('Поиск в переписке')),
 PopupMenuItem(value:HistoryView.saved,child:Text('Избранные сообщения')),
 PopupMenuItem(value:HistoryView.pinned,child:Text('Закреплённые сообщения'))]),if(safetyCode!=null)IconButton(onPressed:verify,tooltip:'Код безопасности',icon:Icon(verifiedRoster==null?Icons.lock_open:Icons.lock))]);
 final Widget body;
 if(verifiedRoster==null){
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
 for(final m in messages.reversed)GestureDetector(onTap:m['file']!=null?()=>download(m):null,onLongPress:()=>messageMenu(m),onSecondaryTap:()=>messageMenu(m),child:Align(alignment:m['sender_id']==widget.uid?Alignment.centerRight:Alignment.centerLeft,child:Container(constraints:const BoxConstraints(maxWidth:420),margin:const EdgeInsets.all(4),padding:EdgeInsets.all(widget.prefs.compact?8:12),decoration:BoxDecoration(color:m['sender_id']==widget.uid?widget.prefs.accent:const Color(0xff263747),borderRadius:BorderRadius.circular(widget.prefs.radius)),child:Text(m['file']==null?m['body'].toString():isRecordedVoice((m['file'] as PrivateAttachment).name)?'🎙 Голосовое сообщение · Воспроизвести':isRecordedVideo((m['file'] as PrivateAttachment).name)?'🎥 Видеосообщение · Открыть':'📎 ${m["body"]} · Скачать',style:TextStyle(color:Colors.white,fontSize:widget.prefs.size,fontWeight:widget.prefs.bold?FontWeight.bold:FontWeight.normal)))))
 ])),
 if(progress!=null)LinearProgressIndicator(value:progress==1?null:progress,semanticsLabel:'Загрузка файла'),
 SafeArea(top:false,child:Material(child:Row(children:[PopupMenuButton<String>(enabled:!sending,onSelected:(v)=>attach(v!='file',camera:v=='camera',capture:v=='voice'||v=='video'?v:null),tooltip:'Прикрепить файл',icon:const Icon(Icons.attach_file),itemBuilder:(_)=>[
 const PopupMenuItem(value:'photo',child:Text('Фото из галереи')),if(Platform.isAndroid||Platform.isWindows)const PopupMenuItem(value:'voice',child:Text('Голосовое сообщение')),if(Platform.isAndroid)const PopupMenuItem(value:'video',child:Text('Видеосообщение')),if(widget.prefs.cameraCapture&&Platform.isAndroid)const PopupMenuItem(value:'camera',child:Text('Сделать фото')),const PopupMenuItem(value:'file',child:Text('Видео, музыка или документ'))]),Expanded(child:TextField(controller:input,enabled:draftReady,maxLength:widget.prefs.textLimit,decoration:const InputDecoration(hintText:'Зашифрованное сообщение',counterText:''),onSubmitted:(_)=>send())),if(widget.prefs.premium)IconButton(tooltip:'NEXUS Premium эмодзи',onPressed:chooseEmoji,icon:const Icon(Icons.emoji_emotions_outlined)),IconButton(onPressed:sending?null:send,icon:const Icon(Icons.send))])))
 ]));
 }
 final content=Stack(children:[Positioned.fill(child:body),if(widget.prefs.frameMetrics&&!widget.embedded)Positioned(top:0,left:0,right:0,child:IgnorePointer(child:PerformanceOverlay.allEnabled()))]);
 return widget.embedded?Column(children:[bar,Expanded(child:content)]):Scaffold(appBar:bar,body:content);
 }
}
,caseSensitive:false).hasMatch(file.name)){
       final dir=await Directory.systemTemp.createTemp('nexchat-quality-');
       try{
         final temp=File('${dir.path}/video.mp4');await temp.writeAsBytes(clear,flush:true);
         Map<String,dynamic>? info;
         try{info=await const MethodChannel('nexchat/capture').invokeMapMethod<String,dynamic>('metadata',{'path':temp.path});}catch(_){}
         if(!mounted)return;
         final details=info==null?'Характеристики неизвестны':'${info['width']}×${info['height']} · ${(info['fps'] as num).toStringAsFixed(1)} FPS';
         final export=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('NEXUS Premium · оригинал видео'),content:Text('$details\nСохранение без перекодирования. 2K и 120 FPS доступны, если присутствуют в исходном файле.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Открыть / обычное действие')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Скачать оригинал'))]));
         if(export==true&&mounted){await FilePicker.platform.saveFile(dialogTitle:'Сохранить оригинал видео',fileName:file.name,bytes:clear);return;}
       }finally{try{await dir.delete(recursive:true);}catch(_){}}
     }
     if(!mounted)return;
     if(isRecordedVoice(file.name)||(isRecordedVideo(file.name)&&Platform.isAndroid)){
       await showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(_)=>RecordedPlayback(bytes:clear,video:isRecordedVideo(file.name)));
     }else{
       await FilePicker.platform.saveFile(dialogTitle:'Сохранить расшифрованный файл',fileName:file.name,bytes:clear);
     }
   }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось проверить или сохранить файл')));}
   finally{client.close(force:true);transfer=null;if(mounted)setState(()=>sending=false);}
 }
 Future<void> messageMenu(Map<String,dynamic> message) async {
   final own=message['sender_id']==widget.uid;
   final saved=message['saved']==true,pinned=message['pinned']==true;
   final action=await showModalBottomSheet<String>(context:context,builder:(c)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
     ListTile(leading:const Icon(Icons.bookmark_outline),title:Text(saved?'Убрать из избранного':'Добавить в избранное'),onTap:()=>Navigator.pop(c,saved?'unsave':'save')),
     ListTile(leading:const Icon(Icons.push_pin_outlined),title:Text(pinned?'Открепить':'Закрепить в чате'),onTap:()=>Navigator.pop(c,pinned?'unpin':'pin')),
     ListTile(leading:const Icon(Icons.visibility_off_outlined),title:const Text('Удалить у себя'),onTap:()=>Navigator.pop(c,'hide')),
     if(own)ListTile(leading:const Icon(Icons.delete_outline),title:const Text('Удалить у всех'),onTap:()=>Navigator.pop(c,'remove')),
   ])));
   if(action==null||!mounted)return;
   if(action=='hide'||action=='remove'){
     final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
       title:Text(action=='hide'?'Удалить у себя?':'Удалить у всех?'),
       content:Text(action=='hide'?'Сообщение исчезнет на ваших устройствах.':'Сообщение будет удалено из истории участников.'),
       actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))],
     ));
     if(confirmed!=true||!mounted)return;
   }
   try{
     final uri=Uri.parse('$base$path/messages/${message['id']}');
     final r=await http.put(uri,headers:headers,body:jsonEncode({'action':action})).timeout(const Duration(seconds:30));
     if(r.statusCode!=200)throw StateError('Действие недоступно');
     if(mounted && (action=='hide'||action=='remove'))setState(()=>messages.removeWhere((m)=>m['id']==message['id']));
   }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось изменить сообщение')));}
 }
 void reconnect(int attempt){
 if(!mounted||disposed||attempt!=generation||verifiedRoster==null)return;
 setState(()=>connected=false);retry?.cancel();retry=Timer(const Duration(seconds:5),connect);
 }
 Future<void> send() async{
 final body=input.text.trim(),roster=verifiedRoster;
 if(body.isEmpty||sending||roster==null||disposed)return;
 if(utf8.encode(body).length>widget.prefs.textLimit){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Сообщение слишком длинное')));return;}
 setState(()=>sending=true);
 try{
  final fresh=await widget.multi.roster(chatId);
  if(!await widget.multi.trusted(chatId,fresh)){await prepare();return;}
  final envelope=await widget.multi.encrypt(body,chatId,fresh);
  if(disposed||verifiedRoster!=roster)return;
  final r=await http.post(Uri.parse('$base$path/messages'),headers:headers,body:jsonEncode({'body':envelope})).timeout(const Duration(seconds:30));
  if(r.statusCode==409){await prepare();return;}
  if(r.statusCode!=201)throw Exception();
  if(mounted&&!disposed&&input.text.trim()==body){input.clear();persistDraft();}
 }catch(_){if(mounted&&!disposed)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Зашифрованное сообщение не отправлено')));}
 finally{if(mounted&&!disposed)setState(()=>sending=false);}
 }
 @override void dispose(){disposed=true;transfer?.close(force:true);persistDraft();generation++;retry?.cancel();socket?.close();input.dispose();verifiedRoster=null;messages.clear();super.dispose();}
 @override Widget build(BuildContext context){
 final bar=AppBar(automaticallyImplyLeading:!widget.embedded,title:InkWell(onTap:openContact,child:Row(children:[CircleAvatar(backgroundImage:widget.chat['avatar']==null?null:MemoryImage(base64Decode(widget.chat['avatar'] as String)),child:widget.chat['avatar']==null?const Icon(Icons.person):null),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(widget.chat['title'].toString(),maxLines:1,overflow:TextOverflow.ellipsis),Text(verifiedRoster==null?'Ключи не подтверждены':connected?'E2EE · ключ подтверждён':'E2EE · подключение…',style:const TextStyle(fontSize:12))]))])),actions:[if(verifiedRoster!=null)PopupMenuButton<HistoryView>(onSelected:openHistory,itemBuilder:(_)=>const [
 PopupMenuItem(value:HistoryView.search,child:Text('Поиск в переписке')),
 PopupMenuItem(value:HistoryView.saved,child:Text('Избранные сообщения')),
 PopupMenuItem(value:HistoryView.pinned,child:Text('Закреплённые сообщения'))]),if(safetyCode!=null)IconButton(onPressed:verify,tooltip:'Код безопасности',icon:Icon(verifiedRoster==null?Icons.lock_open:Icons.lock))]);
 final Widget body;
 if(verifiedRoster==null){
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
 for(final m in messages.reversed)GestureDetector(onTap:m['file']!=null?()=>download(m):null,onLongPress:()=>messageMenu(m),onSecondaryTap:()=>messageMenu(m),child:Align(alignment:m['sender_id']==widget.uid?Alignment.centerRight:Alignment.centerLeft,child:Container(constraints:const BoxConstraints(maxWidth:420),margin:const EdgeInsets.all(4),padding:EdgeInsets.all(widget.prefs.compact?8:12),decoration:BoxDecoration(color:m['sender_id']==widget.uid?widget.prefs.accent:const Color(0xff263747),borderRadius:BorderRadius.circular(widget.prefs.radius)),child:Text(m['file']==null?m['body'].toString():isRecordedVoice((m['file'] as PrivateAttachment).name)?'🎙 Голосовое сообщение · Воспроизвести':isRecordedVideo((m['file'] as PrivateAttachment).name)?'🎥 Видеосообщение · Открыть':'📎 ${m["body"]} · Скачать',style:TextStyle(color:Colors.white,fontSize:widget.prefs.size,fontWeight:widget.prefs.bold?FontWeight.bold:FontWeight.normal)))))
 ])),
 if(progress!=null)LinearProgressIndicator(value:progress==1?null:progress,semanticsLabel:'Загрузка файла'),
 SafeArea(top:false,child:Material(child:Row(children:[PopupMenuButton<String>(enabled:!sending,onSelected:(v)=>attach(v!='file',camera:v=='camera',capture:v=='voice'||v=='video'?v:null),tooltip:'Прикрепить файл',icon:const Icon(Icons.attach_file),itemBuilder:(_)=>[
 const PopupMenuItem(value:'photo',child:Text('Фото из галереи')),if(Platform.isAndroid||Platform.isWindows)const PopupMenuItem(value:'voice',child:Text('Голосовое сообщение')),if(Platform.isAndroid)const PopupMenuItem(value:'video',child:Text('Видеосообщение')),if(widget.prefs.cameraCapture&&Platform.isAndroid)const PopupMenuItem(value:'camera',child:Text('Сделать фото')),const PopupMenuItem(value:'file',child:Text('Видео, музыка или документ'))]),Expanded(child:TextField(controller:input,enabled:draftReady,maxLength:widget.prefs.textLimit,decoration:const InputDecoration(hintText:'Зашифрованное сообщение',counterText:''),onSubmitted:(_)=>send())),if(widget.prefs.premium)IconButton(tooltip:'NEXUS Premium эмодзи',onPressed:chooseEmoji,icon:const Icon(Icons.emoji_emotions_outlined)),IconButton(onPressed:sending?null:send,icon:const Icon(Icons.send))])))
 ]));
 }
 final content=Stack(children:[Positioned.fill(child:body),if(widget.prefs.frameMetrics&&!widget.embedded)Positioned(top:0,left:0,right:0,child:IgnorePointer(child:PerformanceOverlay.allEnabled()))]);
 return widget.embedded?Column(children:[bar,Expanded(child:content)]):Scaffold(appBar:bar,body:content);
 }
}
