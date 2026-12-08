import 'dart:async';
import 'e2ee.dart';
import 'multi_e2ee.dart';
import 'device_settings.dart';
import 'telegram_account.dart';
import 'nex_browser.dart';
import 'account_settings.dart';
import 'chat_preferences.dart';
import 'conversation_tools.dart';
import 'chat_outbox.dart';
import 'connection_manager.dart';
import 'chat_timing.dart';
import 'attachments.dart';
import 'contact_profile.dart';
import 'profile_music.dart';
import 'message_capture.dart';
import 'premium.dart';
import 'play_billing.dart';
import 'stories.dart';
import 'nex_extras.dart';
import 'nex_ai.dart';
import 'nex_ai_chat.dart';
import 'nex_dictation.dart';
import 'chat_appearance.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
const base=String.fromEnvironment('API_URL',defaultValue:'https://nexchat-api-wxqg.onrender.com');
class NetworkHome extends StatefulWidget {
 final Map<String,dynamic> profile; final String token; final Future<void> Function() logout; final VoidCallback toggle;
 const NetworkHome({super.key,required this.profile,required this.token,required this.logout,required this.toggle});
 @override State<NetworkHome> createState()=>_NetworkHomeState();
}
class _NetworkHomeState extends State<NetworkHome> with WidgetsBindingObserver{
 bool foreground=true;
 Stopwatch? openedChat;
 String? chatListResponse; DateTime? premiumChecked;
 List<dynamic> chats=[]; Map<String,dynamic>? selected; String? error; Timer? timer;
 bool loading=false, telegram=false, aiTab=false, aiOpened=false;
 late final ChatPrefs prefs;
 late final PlayBilling billing;
 late final NexE2ee e2ee;
 late final MultiE2ee multi;
 late final ChatOutbox outbox;
 final chatApiClient=http.Client();
 Future<void> registerDevice() async {final device=await multi.register('NEXCHAT / ${Platform.operatingSystem}');if(mounted&&foreground&&device['state']=='active')outbox.connections.warm();}
 Future<void> deviceSettings() async {await Navigator.push(context,MaterialPageRoute(builder:(_)=>DeviceSettings(multi:multi)));if(mounted)setState(()=>selected=null);}
 String folder='Все чаты';
 void preferenceChanged(){if(!mounted)return;timer?.cancel();if(foreground)timer=Timer.periodic(Duration(seconds:prefs.saver?30:10),(_)=>refresh());setState((){});}
 Map<String,String> get headers=>{'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'};
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);e2ee=NexE2ee(widget.profile['id'].toString());multi=MultiE2ee(e2ee,base,widget.token);outbox=ChatOutbox(multi);unawaited(outbox.start().catchError((Object _){}));registerDevice().catchError((Object e){});prefs=ChatPrefs(widget.profile['id'].toString());billing=PlayBilling(prefs,base,widget.token);unawaited(billing.start());prefs.addListener(preferenceChanged);prefs.load().catchError((Object e){});refresh();preferenceChanged();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
   if(state==AppLifecycleState.inactive)return;
   final active=state==AppLifecycleState.resumed;
   if(foreground==active)return;
   foreground=active;preferenceChanged();
   if(!active)outbox.connections.suspend();
   if(active){outbox.connections.resume();if(multi.device?['state']=='active')outbox.connections.warm();unawaited(refresh());outbox.wake();}
 }
 @override void dispose(){WidgetsBinding.instance.removeObserver(this);timer?.cancel();chatApiClient.close();outbox.dispose();billing.dispose();prefs.removeListener(preferenceChanged);prefs.dispose();super.dispose();}
 Future<void> refresh() async {
 if(loading)return;loading=true;
 if(foreground&&multi.device?['state']=='active')outbox.connections.warm();
 try{final r=await chatApiClient.get(Uri.parse('$base/chats'),headers:headers).timeout(const Duration(seconds:30));if(r.statusCode!=200)throw Exception();if(mounted&&(r.body!=chatListResponse||error!=null)){chatListResponse=r.body;setState((){chats=jsonDecode(r.body) as List;error=null;});prefs.recordDiagnostic('chats.ok');if(foreground)unawaited(outbox.warmHistory(chats));}if(mounted&&(premiumChecked==null||DateTime.now().difference(premiumChecked!)>const Duration(minutes:2))){premiumChecked=DateTime.now();try{await refreshPremium(prefs,base,widget.token);}catch(_){if(mounted)prefs.updatePremium(null);}}}catch(_){if(mounted)setState((){error='Не удалось загрузить чаты';prefs.recordDiagnostic('chats.error');});}finally{loading=false;}
 }
 Future<void> add() async {
 String name='';bool secret=false;
 final result=await showDialog<String>(context:context,builder:(c)=>AlertDialog(scrollable:true,title:const Text('Новый чат'),content:StatefulBuilder(builder:(context,update)=>Column(mainAxisSize:MainAxisSize.min,children:[TextField(onChanged:(v)=>name=v,decoration:const InputDecoration(hintText:'@username')),SwitchListTile(title:const Text('Секретный чат'),subtitle:const Text('С обязательной сверкой ключей'),value:secret,onChanged:(v)=>update(()=>secret=v))])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,name.trim().replaceFirst(RegExp(r'^@'),'')),child:const Text('Открыть'))]));
 if(result==null||result.isEmpty)return;
 try{final r=await chatApiClient.post(Uri.parse(secret?'$base/chats/secret':'$base/chats'),headers:headers,body:jsonEncode({'username':result,'secret':secret})).timeout(const Duration(seconds:30));if(r.statusCode!=200)throw Exception();final data=Map<String,dynamic>.from(jsonDecode(r.body) as Map);if(secret&&data['secret']!=true)throw StateError('Сервер не поддерживает секретные чаты');if(mounted)open({...data,'title':result});unawaited(refresh());}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось создать чат. Проверьте имя пользователя.')));}
 }
 Future<void> replyToStory(Map<String,dynamic> story) async {
  final matches=chats.where((c)=>c['secret']!=true && c['peer_id'].toString()==story['user_id'].toString()).toList();
  if(!mounted)return;
  if(matches.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Откройте чат с автором истории и повторите')));return;}
  final chat=Map<String,dynamic>.from(matches.first);
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>LiveChat(opened:openedChat,outbox:outbox,multi:multi,prefs:prefs,chat:chat,token:widget.token,uid:widget.profile['id'].toString(),storyReply:story['id'].toString())));
 }
 void open(Map<String,dynamic> chat){openedChat=ChatTiming.start();if(MediaQuery.sizeOf(context).width>=720){setState(()=>selected=chat);}else{Navigator.push(context,MaterialPageRoute(builder:(_)=>LiveChat(opened:openedChat,outbox:outbox,multi:multi,prefs:prefs,chat:chat,token:widget.token,uid:widget.profile['id'].toString())));}}
 Future<void> debugReload() async {while(loading){await Future<void>.delayed(const Duration(milliseconds:100));if(!mounted)return;}await refresh();if(error!=null)throw StateError('Refresh failed');}
 Future<void> debugClear() async {if(!mounted)return;setState((){chats=[];chatListResponse=null;selected=null;});outbox.clearHistoryMemory();await ChatCache.clearAccount(widget.profile['id'].toString());await debugReload();}
 Future<void> settings() async {final updated=await Navigator.push<Map<String,dynamic>>(context,MaterialPageRoute(builder:(_)=>AccountSettings(billing:billing,profile:widget.profile,token:widget.token,base:base,prefs:prefs,chats:chats,toggleTheme:widget.toggle,reloadChats:debugReload,clearChats:debugClear,addContact:add)));if(updated!=null&&mounted){if(updated['account_removed']==true){await widget.logout();}else{setState(()=>widget.profile.addAll(updated));}}}
 Widget list(){
 final tabs=['Все чаты',...prefs.folders.keys,'Архив'];
 if(!tabs.contains(folder))folder='Все чаты';
 final shown=chats.where((c){final id=c['id'].toString();return folder=='Архив'?prefs.archived.contains(id):!prefs.archived.contains(id)&&(folder=='Все чаты'||(prefs.folders[folder]?.contains(id)??false));}).toList();
 shown.sort((a,b)=>(prefs.pinned.contains(b['id'].toString())?1:0).compareTo(prefs.pinned.contains(a['id'].toString())?1:0));
 return Column(children:[
 StoryStrip(api:StoriesApi(ProfileApi(base,widget.token)),reply:replyToStory),
 SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[for(final t in tabs)Padding(padding:const EdgeInsets.all(4),child:ChoiceChip(label:Text(t),selected:folder==t,onSelected:(_)=>setState(()=>folder=t)))])),
 if(error!=null)TextButton(onPressed:refresh,child:Text(error!)),
 Expanded(child:RefreshIndicator(onRefresh:refresh,child:ListView(physics:const AlwaysScrollableScrollPhysics(),children:[for(final c in shown)Dismissible(key:ValueKey(c['id']),direction:DismissDirection.endToStart,confirmDismiss:(_)async{prefs.applySwipe(c['id'].toString());return false;},background:Container(color:prefs.accent,alignment:Alignment.centerRight,padding:const EdgeInsets.all(16),child:Icon(prefs.swipe=='archive'?Icons.archive:Icons.push_pin,color:Colors.white)),child:ListTile(dense:prefs.compact,visualDensity:prefs.compact?VisualDensity.compact:VisualDensity.standard,leading:CircleAvatar(backgroundImage:c['avatar']==null?null:MemoryImage(base64Decode(c['avatar'] as String)),child:c['avatar']==null?const Icon(Icons.person):null),title:Text("${c['secret']==true?'🔒 ':''}${c['title']}",style:prefs.bold?const TextStyle(fontWeight:FontWeight.bold):null),subtitle:Text('@${c['username']??''}${prefs.three?"\n${c['bio']??'Личный чат'}":''}',maxLines:prefs.three?2:1,overflow:TextOverflow.ellipsis),isThreeLine:prefs.three,trailing:prefs.pinned.contains(c['id'].toString())?const Icon(Icons.push_pin,size:16):null,onTap:()=>open(Map<String,dynamic>.from(c))))])))
 ]);
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:PopupMenuButton<bool>(onSelected:(v)=>setState((){telegram=v;aiTab=false;}),itemBuilder:(_)=>const [PopupMenuItem(value:false,child:Text('NEX аккаунт')),PopupMenuItem(value:true,child:Text('Telegram аккаунт'))],child:Row(mainAxisSize:MainAxisSize.min,children:[Flexible(child:Text(aiTab?'NEX AI':telegram?'Telegram':'NEXCHAT',overflow:TextOverflow.ellipsis)),const Icon(Icons.arrow_drop_down)])),actions:[if(!telegram)IconButton(onPressed:deviceSettings,tooltip:'Доверенные устройства',icon:const Icon(Icons.devices)),if(!telegram)IconButton(onPressed:settings,icon:const Icon(Icons.settings)),IconButton(onPressed:widget.toggle,icon:const Icon(Icons.brightness_6)),IconButton(onPressed:widget.logout,icon:const Icon(Icons.logout))]),body:Stack(children:[Positioned.fill(child:IndexedStack(index:aiTab?1:0,children:[telegram?TelegramAccount(key:ValueKey(widget.profile['id']),uid:widget.profile['id'].toString(),ai:ProfileApi(base,widget.token)):MediaQuery.sizeOf(context).width>=720?Row(children:[SizedBox(width:320,child:list()),const VerticalDivider(width:1),Expanded(child:selected==null?const Center(child:Text('Выберите чат')):LiveChat(opened:openedChat,outbox:outbox,multi:multi,prefs:prefs,key:ValueKey(selected!['id']),chat:selected!,token:widget.token,uid:widget.profile['id'].toString(),embedded:true))]):list(),if(aiOpened)NexAiChat(api:ProfileApi(base,widget.token))else const SizedBox.shrink()])),if(prefs.frameMetrics)Positioned(left:0,right:0,top:0,child:IgnorePointer(child:PerformanceOverlay.allEnabled()))]),bottomNavigationBar:SafeArea(top:false,child:Material(child:Row(children:[Expanded(child:TextButton.icon(onPressed:()=>setState(()=>aiTab=false),icon:Icon(aiTab?Icons.chat_bubble_outline:Icons.chat_bubble),label:const Text('Чаты'))),Expanded(child:TextButton.icon(onPressed:()=>setState((){aiTab=true;aiOpened=true;}),icon:Icon(aiTab?Icons.auto_awesome:Icons.auto_awesome_outlined),label:const Text('NEX AI')))]))),floatingActionButton:telegram||aiTab?null:FloatingActionButton(onPressed:add,child:const Icon(Icons.edit)));
}
class LiveChat extends StatefulWidget{
 final ChatOutbox outbox;
 final MultiE2ee multi;
 final ChatPrefs prefs;final Map<String,dynamic> chat;final String token,uid;final bool embedded;
 final String? storyReply;
 final Stopwatch? opened;
 const LiveChat({super.key,required this.outbox,required this.multi,required this.prefs,required this.chat,required this.token,required this.uid,this.embedded=false,this.storyReply,this.opened});
 @override State<LiveChat> createState()=>_LiveChatState();
}
class _LiveChatState extends State<LiveChat> with WidgetsBindingObserver{
 bool foreground=true;
 Timer? expiry;
 final input=TextEditingController();
 late final ChatDraft draft;
 late final ChatCache cache;
 StreamSubscription<ChatRow>? receipts;
 final accepted=<String,ChatRow>{};
 final wire=<String,ChatRow>{};
 final decoded=<String,ChatRow>{};
 final rowVersions=<String,String>{};
 String? resumeKeys;
 final older=<ChatRow>[];
 final scroll=ScrollController();
 List<String> window=[];
 bool hasOlder=false,loadingOlder=false,hasSnapshot=false,persisting=false;
 bool accessDenied=false,resolvedSecret=false;
 bool get secret=>resolvedSecret || widget.chat['secret']==true;
 String? localPin;
 Future<void> _frames=Future.value();
 final client=http.Client();
 void observeQueue(){if(mounted&&!disposed)setState((){});}
 Future<void> restoreCache()async{
   if(secret)return;
   try{
     final pin=await MultiE2ee.storage.read(key:widget.multi.pinKey(chatId));
     if(pin==null||disposed)return;
     final rows=await cache.load(pin);
     if(!disposed&&!accessDenied&&!hasSnapshot && (candidateRoster==null || localPin==pin) && (keyError==null || candidateRoster==null)){
       setState((){localPin=pin;messages=rows;});if(rows.isNotEmpty)ChatTiming.painted('cached_history',widget.opened);
     }
   }catch(_){}
 }
 void scrollChanged(){
   if(scroll.hasClients&&scroll.position.maxScrollExtent-scroll.offset<160)unawaited(loadOlder());
 }
 Future<void> loadOlder()async{
   final roster=verifiedRoster;
   if(loadingOlder||!hasOlder||roster==null||messages.isEmpty)return;
   loadingOlder=true;
   final first=messages.first['id'].toString();
   try{
     final uri=Uri.parse('$base$path/messages').replace(queryParameters:{'before':first});
     final response=await client.get(uri,headers:headers).timeout(const Duration(seconds:20));
     if(response.statusCode!=200)return;
     final rows=jsonDecode(response.body) as List;
     final clear=await decodePage(rows,roster);
     if(disposed||verifiedRoster!=roster||messages.isEmpty||messages.first['id']!=first)return;
     final seen=messages.map((r)=>r['id']).toSet();
     final extra=clear.where((r)=>seen.add(r['id'])).toList();
     setState((){older.insertAll(0,extra);messages=[...extra,...messages];hasOlder=rows.length==100;});
   }catch(_){}finally{loadingOlder=false;if(!disposed)scheduleExpiry();}
 }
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
     if(widget.storyReply!=null){input.text='[Ответ на историю ${widget.storyReply}]\n$text';}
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
 ChatSubscription? subscription;
 Timer? retry;
 int reconnects=0;
 final jitter=Random();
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
 Future<void> dictate() async {
  if(!draftReady||sending||disposed)return;
  final original=input.value;
  final words=await openDictation(context);
  if(!mounted||disposed||words==null||input.text!=original.text||sending)return;
  final next=insertDictation(original,words);
  if(!dictationFits(next,widget.prefs.textLimit)){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Текст превышает лимит сообщения')));return;}
  input.value=next;
 }
 Future<void> editWithAi() async {
  if(!draftReady||sending)return;
  final original=input.text;
  final result=await openNexAi(context,ProfileApi(base,widget.token),original);
  if(!mounted||disposed||result==null||input.text!=original)return;
  if(utf8.encode(result).length>widget.prefs.textLimit){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Результат превышает лимит сообщения')));return;}
  input.text=result;input.selection=TextSelection.collapsed(offset:result.length);
 }
 Future<void> quickReplies() async {
  if(!draftReady)return;
  final reply=await showModalBottomSheet<String>(context:context,builder:(c)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[const ListTile(title:Text('Быстрые ответы · локальные шаблоны')),for(final t in const ['Спасибо!','Хорошо, договорились.','Сейчас не могу, отвечу позже.','Можешь уточнить?'])ListTile(title:Text(t),onTap:()=>Navigator.pop(c,t))])));
  if(reply==null||!mounted)return;
  final next=input.text.isEmpty?reply:'${input.text} $reply';
  if(utf8.encode(next).length<=widget.prefs.textLimit){input.text=next;input.selection=TextSelection.collapsed(offset:next.length);}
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
 void appearanceChanged(){if(mounted&&!disposed)setState((){});}
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);ChatTiming.painted('chat_frame',widget.opened);widget.prefs.addListener(appearanceChanged);draft=ChatDraft(widget.uid,chatId);cache=secret?ChatCache(widget.uid,chatId):widget.outbox.historyCache(chatId);scroll.addListener(scrollChanged);
 widget.outbox.addListener(observeQueue);
 receipts=widget.outbox.acknowledgements.stream.listen((row){if(disposed||row['chat']!=chatId)return;
   if(!messages.any((m)=>m['client_id']==row['id']))setState(()=>accepted[row['id']]=row);});
 restoreDraft();restoreCache();prepare();}
 Future<void> prepare() async {
 if(preparing||disposed||!foreground)return;
 setState((){preparing=true;keyError=null;verifiedRoster=null;candidateRoster=null;safetyCode=null;connected=false;});
 replyBaseline=false;generation++;retry?.cancel();subscription?.close();subscription=null;
 try{
  final device=widget.multi.device?['state']=='active'?widget.multi.device!:await widget.multi.register('NEXCHAT / ${Platform.operatingSystem}');
  if(device['state']!='active')throw StateError('Подтвердите это устройство в разделе доверенных устройств на старом устройстве.');
  widget.outbox.connections.warm();
  final roster=await widget.multi.roster(chatId);
  if(roster.any((d)=>d['chat_secret']==true))resolvedSecret=true;
  final expected=widget.chat['peer_id']?.toString();
  if(expected!=null&&roster.any((d)=>d['user_id']!=widget.uid&&d['user_id']!=expected))throw StateError('Участник изменился');
  final fingerprintFuture=widget.multi.fingerprint(chatId,roster);
  final previousFuture=MultiE2ee.storage.read(key:widget.multi.pinKey(chatId));
  final trusted=await widget.multi.establish(chatId,roster,secret:secret);
  final fingerprint=await fingerprintFuture;
  final previous=await previousFuture;
  if(!mounted||disposed)return;
  accessDenied=false;
  final stalePin=localPin!=null&&localPin!=fingerprint;
  setState((){if(stalePin){messages=[];older.clear();decoded.clear();wire.clear();rowVersions.clear();resumeKeys=null;window=[];hasSnapshot=false;}candidateRoster=roster;safetyCode=fingerprint;verifiedRoster=trusted?roster:null;localPin=trusted?fingerprint:null;
    if(!trusted){messages=[];older.clear();decoded.clear();wire.clear();rowVersions.clear();resumeKeys=null;window=[];keyError=previous==null?'Сверьте код секретного чата с собеседником.':'Состав устройств изменился. Перед отправкой сверьте новый код с собеседником.';}});
  if(!trusted && !secret){await cache.save(fingerprint,[]);}
  if(trusted && !disposed){widget.outbox.rememberRoster(chatId,roster);widget.outbox.wake();unawaited(connect());}
 }catch(e){if(mounted&&!disposed){
    accessDenied=e is DeviceAccessException && [401,403,404].contains(e.status);
    setState((){keyError=e.toString();if(accessDenied){localPin=null;messages=[];older.clear();decoded.clear();wire.clear();rowVersions.clear();resumeKeys=null;}});
    if(accessDenied){unawaited(cache.save('',[]).catchError((Object _){}));}
    if(!accessDenied && !secret && widget.chat['peer_id']!=null && verifiedRoster==null && messages.isEmpty){
      unawaited(restoreLegacy(generation));
    }
    retry?.cancel();if(!accessDenied)retry=Timer(const Duration(seconds:6),prepare);
 }}
 finally{if(mounted&&!disposed)setState(()=>preparing=false);}
 }
 Future<void> restoreLegacy(int attempt) async {
   try{
     final peer=widget.chat['peer_id'].toString();
     if(await widget.multi.core.pinned(peer)==null)return;
     final result=await client.get(Uri.parse('$base$path/messages'),headers:headers).timeout(const Duration(seconds:15));
     if(result.statusCode!=200)return;
     final rows=(jsonDecode(result.body) as List).where((r){
       if(r['body'] is! String || r['encryption_version']==2)return false;
       try{return (jsonDecode(r['body']) as Map)['v']==1;}catch(_){return false;}
     }).toList();
     final legacy=await decodePage(rows,[]);
     if(!disposed && generation==attempt && verifiedRoster==null && !accessDenied){
       setState(()=>messages=legacy.where((r)=>r['legacy']==true).toList());
     }
   }catch(_){}
 }
 Future<void> verify() async{
 if(preparing||disposed||candidateRoster==null||safetyCode==null)return;
 final roster=candidateRoster!,code=safetyCode!;
 final agreed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
 scrollable:true,
 title:const Text('Проверка устройств переписки'),
 content:Column(mainAxisSize:MainAxisSize.min,children:[
 Text('Ваших устройств: ${roster.where((d)=>d['user_id']==widget.uid).length}. У собеседника: ${roster.where((d)=>d['user_id']!=widget.uid).length}. Проверьте количество и полный код лично с собеседником. После добавления или отзыва устройства код изменится.'),
 for(final d in roster)FutureBuilder<String>(future:widget.multi.deviceCode(d),builder:(context,snapshot)=>ListTile(dense:true,title:Text(d['user_id']==widget.uid?'Ваше устройство':'Устройство собеседника'),subtitle:SelectableText(snapshot.data??'Проверка ключа…'))),
 const SizedBox(height:16),SelectableText(code,textAlign:TextAlign.center,style:const TextStyle(fontSize:19,fontFamily:'monospace')),
 const SizedBox(height:12),const Text('Не подтверждайте код, полученный в этой переписке.')
 ]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Коды совпадают'))]));
 if(agreed!=true||!mounted||disposed||candidateRoster!=roster)return;
 try{final fresh=await widget.multi.roster(chatId);if(await widget.multi.fingerprint(chatId,fresh)!=code)throw StateError('Состав устройств изменился');await widget.multi.trust(chatId,fresh);await prepare();}
 catch(e){if(mounted&&!disposed)setState(()=>keyError=e.toString());}
 }
 Future<void> connect() async{
 if(disposed||!foreground||verifiedRoster==null)return;
 final attempt=++generation;
 retry?.cancel();
 subscription?.close();
 subscription=null;
 try{
  subscription=widget.outbox.connections.subscribe(chatId,
    (event){_frames=_frames.then((_)=>receive(event,attempt)).catchError((Object _){});},
    ()=>reconnect(attempt), resumeKeys:resumeKeys==safetyCode?resumeKeys:null,
    versions:resumeKeys==safetyCode?rowVersions:const <String,String>{});
 }catch(_){reconnect(attempt);}
 }
 Future<void> receive(dynamic event,int attempt) async{
 final roster=verifiedRoster;
 if(roster==null||disposed||attempt!=generation)return;
 try{
  final frame=jsonDecode(event as String);
  final List rows;
  final List<String> ids;
  if(frame is Map && frame['type']=='window'){
    if(frame['keys']!=safetyCode){
      setState((){verifiedRoster=null;localPin=null;connected=false;keyError='Изменились ключи. Проверяем устройства…';});
      rowVersions.clear();resumeKeys=null;wire.clear();decoded.clear();older.clear();window=[];
      generation++;subscription?.close();subscription=null;scheduleReconnect(prepare);return;
    }
    rows=frame['upserts'] as List;ids=(frame['ids'] as List).cast<String>();
  }else{
    rows=frame as List;ids=rows.map((r)=>r['id'] as String).toList();
  }
  // Stage updates so a disconnected or superseded frame cannot leave the
  // ciphertext map ahead of its verified plaintext and resume versions.
  final nextWire=Map<String,ChatRow>.of(wire);
  final nextDecoded=Map<String,ChatRow>.of(decoded);
  final nextVersions=Map<String,String>.of(rowVersions);
  final changed=<dynamic>[];
  for(final raw in rows){
    final row=Map<String,dynamic>.from(raw as Map),id=row['id'] as String;
    final old=wire[id];
    if(old!=null && decoded[id]!=null && old['body']==row['body'] && old['sender_id']==row['sender_id'] && old['has_attachment']==row['has_attachment'] && old['encryption_version']==row['encryption_version']){
      nextDecoded[id]={...decoded[id]!,...row,'body':decoded[id]!['body']};
    }else{changed.add(row);}
    nextWire[id]=row;
  }
  final clear=await decodePage(changed,roster);
  if(disposed||attempt!=generation)return;
  for(final row in clear){nextDecoded[row['id']]=row;}
  final live=ids.toSet();
  if(live.length!=ids.length || ids.any((id)=>!nextWire.containsKey(id)||!nextDecoded.containsKey(id))){
    throw const FormatException('Incomplete history window');
  }
  if(frame is Map && frame['versions'] is Map){
    final versions=Map<String,String>.from(frame['versions'] as Map);
    for(final raw in rows){
      final id=raw['id'] as String;
      final version=versions[id];
      if(version==null || !RegExp(r'^[0-9a-f]{64}
  if(older.isNotEmpty && window.isNotEmpty && ids.isNotEmpty){
    // A shifted full window evicts its oldest row. Retain it only when
    // paginating, after checking visibility again on the next older-page load.
    if(window.first!=ids.first){older.clear();}
  }
  window=ids;reconnects=0;
  final seen=<String>{};
  final page=ids.map((id)=>decoded[id]).whereType<ChatRow>().map((row){
    final id=row['client_id'] as String?;
    if(id!=null && !seen.add(id))return <String,dynamic>{...row,'client_id':null,'file':null,'verified':false,'body':'Повтор зашифрованного сообщения'};
    return row;
  }).toList();
  final sent=page.map((m)=>m['client_id']).toSet();
  final pendingBefore=widget.outbox.items.where((m)=>m['chat']==chatId && sent.contains(m['id'])).toList();
  for(final item in pendingBefore){if(item['error']!=null){unawaited(widget.outbox.change((list)=>list.removeWhere((r)=>r['id']==item['id'])));}}
  setState((){hasOlder=older.isEmpty?ids.length>=(frame is Map?40:100):hasOlder;hasSnapshot=true;messages=[...older,...page];connected=true;accepted.removeWhere((id,_)=>sent.contains(id));});
  if(!secret && localPin!=null)unawaited(cache.save(localPin!,page).catchError((Object _){}));
  if(frame is Map){
    final incoming=page.where((m)=>m['sender_id']!=widget.uid && m['verified']==true && m['delivered']==false).map((m)=>m['id']).toList();
    if(incoming.isNotEmpty)unawaited(deliver(incoming));
  }
  scheduleExpiry();unawaited(maybeReply(page));widget.outbox.wake();
 }catch(_){if(!disposed&&attempt==generation){
   // A full snapshot repairs any lost/incomplete resume state.
   rowVersions.clear();resumeKeys=null;wire.clear();decoded.clear();window=[];
   subscription?.close();subscription=null;reconnect(attempt);
 }} 
 }
 Future<void> deliver(List<dynamic> ids)async{
   try{await client.post(Uri.parse('$base$path/delivered'),headers:headers,body:jsonEncode({'ids':ids})).timeout(const Duration(seconds:15));}catch(_){}
 }
 Future<List<Map<String,dynamic>>> decodePage(List rows,List<Map<String,dynamic>> roster) async {
 final clear=<Map<String,dynamic>>[];
 Future<Future<String> Function(String,String)>? opener;
 final peer=widget.chat['peer_id']?.toString()??roster.where((d)=>d['user_id']!=widget.uid).firstOrNull?['user_id']?.toString();
 final nonces=<String>{};
 for(final item in rows){
  final m=Map<String,dynamic>.from(item as Map);
  final sender=m['sender_id'].toString();
  bool verified=false;String? clientId;
  PrivateAttachment? file;
  String label='Сообщение не прошло проверку шифрования';
  try{
    if(m['body']==null){label='Старое сообщение без подтверждённого E2EE';}
    else {
      final envelope=m['body'] as String;
      final outer=jsonDecode(envelope) as Map;
      if(outer['v']==1 && m['encryption_version']!=2 && !secret && peer!=null){
        label='Сообщение E2EE v1 · нужен ранее сверенный ключ';
        final nonce='v1:${outer['n']}';
        if(nonces.add(nonce)){
          label=await widget.multi.core.openLegacy(envelope,chatId,peer,sender);
          m['legacy']=true;
        }
      }else if(outer['v']!=2){label='Сообщение предыдущей версии E2EE';}
      else{
        final id=(jsonDecode(outer['payload'] as String) as Map)['id'] as String;
        if(!nonces.contains(id)){
          opener??=widget.multi.pageDecryptor(chatId,roster);
          final clear=await (await opener)(envelope,sender);
          if(m['has_attachment']==true){
            file=PrivateAttachment.parse(clear);
            label=file.name;
          }else{
            label=clear;
          }
          clientId=id;nonces.add(id);
          verified=true;
        }
      }
    }
  }catch(_){}
  clear.add({...m,'client_id':clientId,'body':label,'verified':verified,'file':file});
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
     if(widget.prefs.premium&&Platform.isAndroid&&RegExp(r'\.mp4$',caseSensitive:false).hasMatch(file.name)){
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
     if(message['verified']==true&&message['file']==null)ListTile(leading:const Icon(Icons.translate),title:const Text('Перевести с NEX AI'),onTap:()=>Navigator.pop(c,'translate')),
     ListTile(leading:const Icon(Icons.bookmark_outline),title:Text(saved?'Убрать из избранного':'Добавить в избранное'),onTap:()=>Navigator.pop(c,saved?'unsave':'save')),
     ListTile(leading:const Icon(Icons.push_pin_outlined),title:Text(pinned?'Открепить':'Закрепить в чате'),onTap:()=>Navigator.pop(c,pinned?'unpin':'pin')),
     ListTile(leading:const Icon(Icons.visibility_off_outlined),title:const Text('Удалить у себя'),onTap:()=>Navigator.pop(c,'hide')),
     if(own)ListTile(leading:const Icon(Icons.delete_outline),title:const Text('Удалить у всех'),onTap:()=>Navigator.pop(c,'remove')),
   ])));
   if(action==null||!mounted)return;
   if(action=='translate'){await openNexAi(context,ProfileApi(base,widget.token),message['body'].toString(),translationOnly:true);return;}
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
     if(mounted && (action=='hide'||action=='remove')){
       setState((){messages.removeWhere((m)=>m['id']==message['id']);older.removeWhere((m)=>m['id']==message['id']);});
       if(!secret&&localPin!=null)await cache.save(localPin!,messages);
     }
   }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось изменить сообщение')));}
 }
 void reconnect(int attempt){
 if(!mounted||disposed||!foreground||attempt!=generation||verifiedRoster==null)return;
 setState(()=>connected=false);scheduleReconnect(connect);
 }
 void scheduleReconnect(Future<void> Function() action){
   retry?.cancel();
   if(disposed||!foreground)return;
   final delay=500*(1<<reconnects.clamp(0,6));
   reconnects=(reconnects+1).clamp(0,6);
   retry=Timer(Duration(milliseconds:delay+jitter.nextInt(delay~/2+1)),action);
 }
 Future<void> send() async{
 final original=input.text,body=original.trim(),pin=localPin;
 if(body.isEmpty||persisting||pin==null||disposed)return;
 if(utf8.encode(body).length>widget.prefs.textLimit){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Сообщение слишком длинное')));return;}
 final timer=ChatTiming.start();persisting=true;
 try{
   await widget.outbox.enqueue(chatId,body,widget.multi.newId(),pin);
   if(!disposed){ChatTiming.painted('queued_frame',timer);if(input.text==original){input.clear();persistDraft();}}
 }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось сохранить сообщение в очереди')));}
 finally{persisting=false;}
 }
 void scheduleExpiry(){
   expiry?.cancel();
   final now=DateTime.now().toUtc();
   final times=messages.map((r)=>DateTime.tryParse(r['expires_at']?.toString()??'')).whereType<DateTime>();
   if(times.isEmpty)return;
   final first=times.reduce((a,b)=>a.isBefore(b)?a:b);
   expiry=Timer(first.isBefore(now)?Duration.zero:first.difference(now),(){
     if(disposed)return;
     final instant=DateTime.now().toUtc();
     bool expired(ChatRow row){final t=DateTime.tryParse(row['expires_at']?.toString()??'');return t!=null&&!t.isAfter(instant);}
     setState((){messages.removeWhere(expired);older.removeWhere(expired);decoded.removeWhere((_,r)=>expired(r));});
     scheduleExpiry();
   });
 }
 @override void didChangeAppLifecycleState(AppLifecycleState state){
   if(state==AppLifecycleState.inactive || disposed)return;
   final active=state==AppLifecycleState.resumed;
   if(foreground==active)return;
   foreground=active;
   if(active){scheduleExpiry();unawaited(prepare());}
   else{generation++;retry?.cancel();subscription?.close();subscription=null;connected=false;persistDraft();}
 }
 @override void dispose(){disposed=true;WidgetsBinding.instance.removeObserver(this);expiry?.cancel();client.close();receipts?.cancel();widget.outbox.removeListener(observeQueue);scroll.dispose();widget.prefs.removeListener(appearanceChanged);transfer?.close(force:true);persistDraft();generation++;retry?.cancel();subscription?.close();input.dispose();verifiedRoster=null;messages.clear();super.dispose();}
 Widget messageBubble(Map<String,dynamic> m,ChatLook look){
  final own=m['sender_id']==widget.uid,prefs=widget.prefs;
  final textColor=look.textColor(own,prefs.accent,prefs.bubbleGradient);
  final time=DateTime.tryParse(m['created_at']?.toString()??'')?.toLocal();
  final label=m['file']==null?m['body'].toString():isRecordedVoice((m['file'] as PrivateAttachment).name)?'🎙 Голосовое сообщение · Воспроизвести':isRecordedVideo((m['file'] as PrivateAttachment).name)?'🎥 Видеосообщение · Открыть':'📎 ${m["body"]} · Скачать';
  return GestureDetector(onTap:m['file']!=null?()=>download(m):null,onLongPress:m['local']==true?null:()=>messageMenu(m),onSecondaryTap:m['local']==true?null:()=>messageMenu(m),child:Align(alignment:own?Alignment.centerRight:Alignment.centerLeft,child:Container(constraints:const BoxConstraints(maxWidth:420),margin:EdgeInsets.all(look.spacing),padding:EdgeInsets.all(prefs.compact?8:12),decoration:BoxDecoration(color:look.bubble(own,prefs.accent),gradient:own?look.gradient(prefs.accent,prefs.bubbleGradient):null,borderRadius:BorderRadius.circular(look.radius??prefs.radius)),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.end,children:[
    NexLinkText(label,account:widget.uid,style:TextStyle(color:textColor,fontSize:look.fontSize??prefs.size,fontFamily:look.family,fontWeight:prefs.bold?FontWeight.bold:FontWeight.normal)),
    if(m['legacy']==true)Text('Архив E2EE v1',style:TextStyle(color:textColor,fontSize:11)),
    if(own && m['status']!=null)Text(m['status'] as String,style:TextStyle(color:textColor,fontSize:11)),
    if(m['error']!=null)TextButton(onPressed:verifiedRoster==null?null:()=>widget.outbox.retryItem(m['id'],localPin!),child:const Text('Повторить')),
    if(look.timestamps&&time!=null)Padding(padding:const EdgeInsets.only(top:3),child:Text(MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(time)),style:TextStyle(color:textColor,fontSize:11))),
  ]))));
 }
 @override Widget build(BuildContext context){
 final look=widget.prefs.lookFor(chatId);
 final composerColor=look.composer==null?Theme.of(context).colorScheme.surfaceContainerHighest:Color(look.composer!);
 final composerText=ThemeData.estimateBrightnessForColor(composerColor)==Brightness.dark?Colors.white:Colors.black;
 final compactHeader=MediaQuery.sizeOf(context).width<(widget.embedded?1000:480);
 final bar=AppBar(
   automaticallyImplyLeading:!widget.embedded,
   title:InkWell(onTap:openContact,child:Row(children:[
     if(!compactHeader)...[
       CircleAvatar(backgroundImage:widget.chat['avatar']==null?null:MemoryImage(base64Decode(widget.chat['avatar'] as String)),child:widget.chat['avatar']==null?const Icon(Icons.person):null),
       const SizedBox(width:10),
     ],
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
       Text(widget.chat['title'].toString(),maxLines:1,overflow:TextOverflow.ellipsis),
       Text(verifiedRoster==null?'Подключение E2EE…':connected?(secret?'Секретный чат · ключи сверены':'E2EE'):'E2EE · подключение…',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12)),
     ])),
   ])),
   actions:[
     if(safetyCode!=null)IconButton(onPressed:verify,tooltip:'Код безопасности',icon:Icon(verifiedRoster==null?Icons.lock_open:Icons.lock)),
     if(compactHeader)
       PopupMenuButton<String>(
         tooltip:'Действия чата',
         onSelected:(value){
           switch(value){
             case 'appearance': widget.prefs.openAppearance(context,chatId); break;
             case 'games': Navigator.push(context,MaterialPageRoute(builder:(_)=>const NexGames())); break;
             case 'search': openHistory(HistoryView.search); break;
             case 'saved': openHistory(HistoryView.saved); break;
             case 'pinned': openHistory(HistoryView.pinned); break;
           }
         },
         itemBuilder:(_)=>[
           const PopupMenuItem(value:'appearance',child:Text('Оформление этого чата')),
           const PopupMenuItem(value:'games',child:Text('NEX Games · локальная игра')),
           if(verifiedRoster!=null)...const [
             PopupMenuItem(value:'search',child:Text('Поиск в переписке')),
             PopupMenuItem(value:'saved',child:Text('Избранные сообщения')),
             PopupMenuItem(value:'pinned',child:Text('Закреплённые сообщения')),
           ],
         ],
       )
     else ...[
       IconButton(tooltip:'Оформление этого чата',onPressed:()=>widget.prefs.openAppearance(context,chatId),icon:const Icon(Icons.palette_outlined)),
       IconButton(tooltip:'NEX Games · локальная игра',onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const NexGames())),icon:const Icon(Icons.sports_esports)),
       if(verifiedRoster!=null)PopupMenuButton<HistoryView>(onSelected:openHistory,itemBuilder:(_)=>const [
         PopupMenuItem(value:HistoryView.search,child:Text('Поиск в переписке')),
         PopupMenuItem(value:HistoryView.saved,child:Text('Избранные сообщения')),
         PopupMenuItem(value:HistoryView.pinned,child:Text('Закреплённые сообщения')),
       ]),
     ],
   ],
 );
 final Widget body;
 final blocked=accessDenied || verifiedRoster==null && (secret || candidateRoster!=null);
 final pending=<String,ChatRow>{for(final r in widget.outbox.items.where((i)=>i['chat']==chatId))r['id']:r,...accepted}.values;
 final received=messages.map((r)=>r['client_id']).toSet();
 final local=pending.where((r)=>!received.contains(r['id'])).map((r)=><String,dynamic>{...r,'local':true,'sender_id':widget.uid,
   'status':r['error']??(r['server_id']==null?'В очереди':'Отправлено')}).toList();
 final count=messages.length+local.length;
 body=Container(decoration:widget.prefs.background(chatId),child:Column(children:[
 if(verifiedRoster==null && (keyError!=null || blocked))Padding(padding:const EdgeInsets.all(8),child:Column(children:[
 Text(keyError??'Подключение защищённого чата…',textAlign:TextAlign.center),
 if(safetyCode!=null)FilledButton(onPressed:preparing?null:verify,child:const Text('Сравнить код безопасности')),
 if(!preparing)TextButton(onPressed:prepare,child:const Text('Обновить ключи'))])),
 Expanded(child:ListView.builder(controller:scroll,reverse:true,padding:const EdgeInsets.all(16),itemCount:blocked?0:count,itemBuilder:(context,index){
   final i=count-index-1;
   final m=i>=messages.length?local[i-messages.length]:messages[i];
   return KeyedSubtree(key:ValueKey(m['client_id']??m['id']),child:messageBubble({ ...m,
     if(m['sender_id']==widget.uid && m['local']!=true && m['delivered'] is bool)'status':m['delivered']==true?'Доставлено':'Отправлено'},look));
 })),
 if(progress!=null)LinearProgressIndicator(value:progress==1?null:progress,semanticsLabel:'Загрузка файла'),
 SafeArea(top:false,child:Material(child:Row(children:[PopupMenuButton<String>(enabled:!sending&&verifiedRoster!=null,onSelected:(v)=>attach(v!='file',camera:v=='camera',capture:v=='voice'||v=='video'?v:null),tooltip:'Прикрепить файл',icon:const Icon(Icons.attach_file),itemBuilder:(_)=>[
 const PopupMenuItem(value:'photo',child:Text('Фото из галереи')),if(Platform.isAndroid||Platform.isWindows)const PopupMenuItem(value:'voice',child:Text('Голосовое сообщение')),if(Platform.isAndroid)const PopupMenuItem(value:'video',child:Text('Видеосообщение')),if(widget.prefs.cameraCapture&&Platform.isAndroid)const PopupMenuItem(value:'camera',child:Text('Сделать фото')),const PopupMenuItem(value:'file',child:Text('Видео, музыка или документ'))]),Expanded(child:Container(margin:const EdgeInsets.symmetric(vertical:6),decoration:BoxDecoration(color:composerColor,borderRadius:BorderRadius.circular(24)),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[if(look.showAi)NexAiButton(onPressed:draftReady&&!sending?editWithAi:null),Expanded(child:TextField(controller:input,enabled:draftReady&&!sending,maxLength:widget.prefs.textLimit,minLines:1,maxLines:5,style:TextStyle(color:composerText,fontFamily:look.family,fontSize:look.fontSize??widget.prefs.size),decoration:InputDecoration(hintText:'Сообщение',hintStyle:TextStyle(color:composerText.withValues(alpha:.65)),counterText:'',border:InputBorder.none,contentPadding:const EdgeInsets.symmetric(vertical:14,horizontal:4)),onSubmitted:(_)=>send())),if(Platform.isAndroid)NexDictationButton(onPressed:draftReady&&!sending?dictate:null,color:composerText)]))),if(look.showQuick)IconButton(tooltip:'Быстрые ответы',onPressed:draftReady?quickReplies:null,icon:const Icon(Icons.quickreply_outlined)),if(widget.prefs.premium)IconButton(tooltip:'NEXUS Premium эмодзи',onPressed:chooseEmoji,icon:const Icon(Icons.emoji_emotions_outlined)),Padding(padding:const EdgeInsets.only(right:6),child:IconButton.filled(onPressed:localPin==null||!draftReady?null:send,icon:const Icon(Icons.send)))])))
 ]));
 final content=Stack(children:[Positioned.fill(child:body),if(widget.prefs.frameMetrics&&!widget.embedded)Positioned(top:0,left:0,right:0,child:IgnorePointer(child:PerformanceOverlay.allEnabled()))]);
 return widget.embedded?Column(children:[bar,Expanded(child:content)]):Scaffold(appBar:bar,body:content);
 }
}
).hasMatch(version)){
        throw const FormatException('Invalid history version');
      }
      nextVersions[id]=version;
    }
  }else{
    nextVersions.clear(); // Old servers still work, without resume hints.
  }
  nextVersions.removeWhere((id,_)=>!live.contains(id));
  nextWire.removeWhere((id,_)=>!live.contains(id));
  nextDecoded.removeWhere((id,_)=>!live.contains(id));
  wire..clear()..addAll(nextWire);
  decoded..clear()..addAll(nextDecoded);
  rowVersions..clear()..addAll(nextVersions);
  resumeKeys=frame is Map && frame['versions'] is Map?safetyCode:null;
  if(older.isNotEmpty && window.isNotEmpty && ids.isNotEmpty){
    // A shifted full window evicts its oldest row. Retain it only when
    // paginating, after checking visibility again on the next older-page load.
    if(window.first!=ids.first){older.clear();}
  }
  wire.removeWhere((id,_)=>!live.contains(id));decoded.removeWhere((id,_)=>!live.contains(id));
  window=ids;reconnects=0;
  final seen=<String>{};
  final page=ids.map((id)=>decoded[id]).whereType<ChatRow>().map((row){
    final id=row['client_id'] as String?;
    if(id!=null && !seen.add(id))return <String,dynamic>{...row,'client_id':null,'file':null,'verified':false,'body':'Повтор зашифрованного сообщения'};
    return row;
  }).toList();
  final sent=page.map((m)=>m['client_id']).toSet();
  final pendingBefore=widget.outbox.items.where((m)=>m['chat']==chatId && sent.contains(m['id'])).toList();
  for(final item in pendingBefore){if(item['error']!=null){unawaited(widget.outbox.change((list)=>list.removeWhere((r)=>r['id']==item['id'])));}}
  setState((){hasOlder=older.isEmpty?ids.length>=(frame is Map?40:100):hasOlder;hasSnapshot=true;messages=[...older,...page];connected=true;accepted.removeWhere((id,_)=>sent.contains(id));});
  if(!secret && localPin!=null)unawaited(cache.save(localPin!,page).catchError((Object _){}));
  if(frame is Map){
    final incoming=page.where((m)=>m['sender_id']!=widget.uid && m['verified']==true && m['delivered']==false).map((m)=>m['id']).toList();
    if(incoming.isNotEmpty)unawaited(deliver(incoming));
  }
  scheduleExpiry();unawaited(maybeReply(page));widget.outbox.wake();
 }catch(_){if(!disposed&&attempt==generation){subscription?.close();subscription=null;reconnect(attempt);}}
 }
 Future<void> deliver(List<dynamic> ids)async{
   try{await client.post(Uri.parse('$base$path/delivered'),headers:headers,body:jsonEncode({'ids':ids})).timeout(const Duration(seconds:15));}catch(_){}
 }
 Future<List<Map<String,dynamic>>> decodePage(List rows,List<Map<String,dynamic>> roster) async {
 final clear=<Map<String,dynamic>>[];
 Future<Future<String> Function(String,String)>? opener;
 final peer=widget.chat['peer_id']?.toString()??roster.where((d)=>d['user_id']!=widget.uid).firstOrNull?['user_id']?.toString();
 final nonces=<String>{};
 for(final item in rows){
  final m=Map<String,dynamic>.from(item as Map);
  final sender=m['sender_id'].toString();
  bool verified=false;String? clientId;
  PrivateAttachment? file;
  String label='Сообщение не прошло проверку шифрования';
  try{
    if(m['body']==null){label='Старое сообщение без подтверждённого E2EE';}
    else {
      final envelope=m['body'] as String;
      final outer=jsonDecode(envelope) as Map;
      if(outer['v']==1 && m['encryption_version']!=2 && !secret && peer!=null){
        label='Сообщение E2EE v1 · нужен ранее сверенный ключ';
        final nonce='v1:${outer['n']}';
        if(nonces.add(nonce)){
          label=await widget.multi.core.openLegacy(envelope,chatId,peer,sender);
          m['legacy']=true;
        }
      }else if(outer['v']!=2){label='Сообщение предыдущей версии E2EE';}
      else{
        final id=(jsonDecode(outer['payload'] as String) as Map)['id'] as String;
        if(!nonces.contains(id)){
          opener??=widget.multi.pageDecryptor(chatId,roster);
          final clear=await (await opener)(envelope,sender);
          if(m['has_attachment']==true){
            file=PrivateAttachment.parse(clear);
            label=file.name;
          }else{
            label=clear;
          }
          clientId=id;nonces.add(id);
          verified=true;
        }
      }
    }
  }catch(_){}
  clear.add({...m,'client_id':clientId,'body':label,'verified':verified,'file':file});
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
     if(widget.prefs.premium&&Platform.isAndroid&&RegExp(r'\.mp4$',caseSensitive:false).hasMatch(file.name)){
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
     if(message['verified']==true&&message['file']==null)ListTile(leading:const Icon(Icons.translate),title:const Text('Перевести с NEX AI'),onTap:()=>Navigator.pop(c,'translate')),
     ListTile(leading:const Icon(Icons.bookmark_outline),title:Text(saved?'Убрать из избранного':'Добавить в избранное'),onTap:()=>Navigator.pop(c,saved?'unsave':'save')),
     ListTile(leading:const Icon(Icons.push_pin_outlined),title:Text(pinned?'Открепить':'Закрепить в чате'),onTap:()=>Navigator.pop(c,pinned?'unpin':'pin')),
     ListTile(leading:const Icon(Icons.visibility_off_outlined),title:const Text('Удалить у себя'),onTap:()=>Navigator.pop(c,'hide')),
     if(own)ListTile(leading:const Icon(Icons.delete_outline),title:const Text('Удалить у всех'),onTap:()=>Navigator.pop(c,'remove')),
   ])));
   if(action==null||!mounted)return;
   if(action=='translate'){await openNexAi(context,ProfileApi(base,widget.token),message['body'].toString(),translationOnly:true);return;}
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
     if(mounted && (action=='hide'||action=='remove')){
       setState((){messages.removeWhere((m)=>m['id']==message['id']);older.removeWhere((m)=>m['id']==message['id']);});
       if(!secret&&localPin!=null)await cache.save(localPin!,messages);
     }
   }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось изменить сообщение')));}
 }
 void reconnect(int attempt){
 if(!mounted||disposed||!foreground||attempt!=generation||verifiedRoster==null)return;
 setState(()=>connected=false);scheduleReconnect(connect);
 }
 void scheduleReconnect(Future<void> Function() action){
   retry?.cancel();
   if(disposed||!foreground)return;
   final delay=500*(1<<reconnects.clamp(0,6));
   reconnects=(reconnects+1).clamp(0,6);
   retry=Timer(Duration(milliseconds:delay+jitter.nextInt(delay~/2+1)),action);
 }
 Future<void> send() async{
 final original=input.text,body=original.trim(),pin=localPin;
 if(body.isEmpty||persisting||pin==null||disposed)return;
 if(utf8.encode(body).length>widget.prefs.textLimit){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Сообщение слишком длинное')));return;}
 final timer=ChatTiming.start();persisting=true;
 try{
   await widget.outbox.enqueue(chatId,body,widget.multi.newId(),pin);
   if(!disposed){ChatTiming.painted('queued_frame',timer);if(input.text==original){input.clear();persistDraft();}}
 }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось сохранить сообщение в очереди')));}
 finally{persisting=false;}
 }
 void scheduleExpiry(){
   expiry?.cancel();
   final now=DateTime.now().toUtc();
   final times=messages.map((r)=>DateTime.tryParse(r['expires_at']?.toString()??'')).whereType<DateTime>();
   if(times.isEmpty)return;
   final first=times.reduce((a,b)=>a.isBefore(b)?a:b);
   expiry=Timer(first.isBefore(now)?Duration.zero:first.difference(now),(){
     if(disposed)return;
     final instant=DateTime.now().toUtc();
     bool expired(ChatRow row){final t=DateTime.tryParse(row['expires_at']?.toString()??'');return t!=null&&!t.isAfter(instant);}
     setState((){messages.removeWhere(expired);older.removeWhere(expired);decoded.removeWhere((_,r)=>expired(r));});
     scheduleExpiry();
   });
 }
 @override void didChangeAppLifecycleState(AppLifecycleState state){
   if(state==AppLifecycleState.inactive || disposed)return;
   final active=state==AppLifecycleState.resumed;
   if(foreground==active)return;
   foreground=active;
   if(active){scheduleExpiry();unawaited(prepare());}
   else{generation++;retry?.cancel();subscription?.close();subscription=null;connected=false;persistDraft();}
 }
 @override void dispose(){disposed=true;WidgetsBinding.instance.removeObserver(this);expiry?.cancel();client.close();receipts?.cancel();widget.outbox.removeListener(observeQueue);scroll.dispose();widget.prefs.removeListener(appearanceChanged);transfer?.close(force:true);persistDraft();generation++;retry?.cancel();subscription?.close();input.dispose();verifiedRoster=null;messages.clear();super.dispose();}
 Widget messageBubble(Map<String,dynamic> m,ChatLook look){
  final own=m['sender_id']==widget.uid,prefs=widget.prefs;
  final textColor=look.textColor(own,prefs.accent,prefs.bubbleGradient);
  final time=DateTime.tryParse(m['created_at']?.toString()??'')?.toLocal();
  final label=m['file']==null?m['body'].toString():isRecordedVoice((m['file'] as PrivateAttachment).name)?'🎙 Голосовое сообщение · Воспроизвести':isRecordedVideo((m['file'] as PrivateAttachment).name)?'🎥 Видеосообщение · Открыть':'📎 ${m["body"]} · Скачать';
  return GestureDetector(onTap:m['file']!=null?()=>download(m):null,onLongPress:m['local']==true?null:()=>messageMenu(m),onSecondaryTap:m['local']==true?null:()=>messageMenu(m),child:Align(alignment:own?Alignment.centerRight:Alignment.centerLeft,child:Container(constraints:const BoxConstraints(maxWidth:420),margin:EdgeInsets.all(look.spacing),padding:EdgeInsets.all(prefs.compact?8:12),decoration:BoxDecoration(color:look.bubble(own,prefs.accent),gradient:own?look.gradient(prefs.accent,prefs.bubbleGradient):null,borderRadius:BorderRadius.circular(look.radius??prefs.radius)),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.end,children:[
    NexLinkText(label,account:widget.uid,style:TextStyle(color:textColor,fontSize:look.fontSize??prefs.size,fontFamily:look.family,fontWeight:prefs.bold?FontWeight.bold:FontWeight.normal)),
    if(m['legacy']==true)Text('Архив E2EE v1',style:TextStyle(color:textColor,fontSize:11)),
    if(own && m['status']!=null)Text(m['status'] as String,style:TextStyle(color:textColor,fontSize:11)),
    if(m['error']!=null)TextButton(onPressed:verifiedRoster==null?null:()=>widget.outbox.retryItem(m['id'],localPin!),child:const Text('Повторить')),
    if(look.timestamps&&time!=null)Padding(padding:const EdgeInsets.only(top:3),child:Text(MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(time)),style:TextStyle(color:textColor,fontSize:11))),
  ]))));
 }
 @override Widget build(BuildContext context){
 final look=widget.prefs.lookFor(chatId);
 final composerColor=look.composer==null?Theme.of(context).colorScheme.surfaceContainerHighest:Color(look.composer!);
 final composerText=ThemeData.estimateBrightnessForColor(composerColor)==Brightness.dark?Colors.white:Colors.black;
 final compactHeader=MediaQuery.sizeOf(context).width<(widget.embedded?1000:480);
 final bar=AppBar(
   automaticallyImplyLeading:!widget.embedded,
   title:InkWell(onTap:openContact,child:Row(children:[
     if(!compactHeader)...[
       CircleAvatar(backgroundImage:widget.chat['avatar']==null?null:MemoryImage(base64Decode(widget.chat['avatar'] as String)),child:widget.chat['avatar']==null?const Icon(Icons.person):null),
       const SizedBox(width:10),
     ],
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
       Text(widget.chat['title'].toString(),maxLines:1,overflow:TextOverflow.ellipsis),
       Text(verifiedRoster==null?'Подключение E2EE…':connected?(secret?'Секретный чат · ключи сверены':'E2EE'):'E2EE · подключение…',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12)),
     ])),
   ])),
   actions:[
     if(safetyCode!=null)IconButton(onPressed:verify,tooltip:'Код безопасности',icon:Icon(verifiedRoster==null?Icons.lock_open:Icons.lock)),
     if(compactHeader)
       PopupMenuButton<String>(
         tooltip:'Действия чата',
         onSelected:(value){
           switch(value){
             case 'appearance': widget.prefs.openAppearance(context,chatId); break;
             case 'games': Navigator.push(context,MaterialPageRoute(builder:(_)=>const NexGames())); break;
             case 'search': openHistory(HistoryView.search); break;
             case 'saved': openHistory(HistoryView.saved); break;
             case 'pinned': openHistory(HistoryView.pinned); break;
           }
         },
         itemBuilder:(_)=>[
           const PopupMenuItem(value:'appearance',child:Text('Оформление этого чата')),
           const PopupMenuItem(value:'games',child:Text('NEX Games · локальная игра')),
           if(verifiedRoster!=null)...const [
             PopupMenuItem(value:'search',child:Text('Поиск в переписке')),
             PopupMenuItem(value:'saved',child:Text('Избранные сообщения')),
             PopupMenuItem(value:'pinned',child:Text('Закреплённые сообщения')),
           ],
         ],
       )
     else ...[
       IconButton(tooltip:'Оформление этого чата',onPressed:()=>widget.prefs.openAppearance(context,chatId),icon:const Icon(Icons.palette_outlined)),
       IconButton(tooltip:'NEX Games · локальная игра',onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const NexGames())),icon:const Icon(Icons.sports_esports)),
       if(verifiedRoster!=null)PopupMenuButton<HistoryView>(onSelected:openHistory,itemBuilder:(_)=>const [
         PopupMenuItem(value:HistoryView.search,child:Text('Поиск в переписке')),
         PopupMenuItem(value:HistoryView.saved,child:Text('Избранные сообщения')),
         PopupMenuItem(value:HistoryView.pinned,child:Text('Закреплённые сообщения')),
       ]),
     ],
   ],
 );
 final Widget body;
 final blocked=accessDenied || verifiedRoster==null && (secret || candidateRoster!=null);
 final pending=<String,ChatRow>{for(final r in widget.outbox.items.where((i)=>i['chat']==chatId))r['id']:r,...accepted}.values;
 final received=messages.map((r)=>r['client_id']).toSet();
 final local=pending.where((r)=>!received.contains(r['id'])).map((r)=><String,dynamic>{...r,'local':true,'sender_id':widget.uid,
   'status':r['error']??(r['server_id']==null?'В очереди':'Отправлено')}).toList();
 final count=messages.length+local.length;
 body=Container(decoration:widget.prefs.background(chatId),child:Column(children:[
 if(verifiedRoster==null && (keyError!=null || blocked))Padding(padding:const EdgeInsets.all(8),child:Column(children:[
 Text(keyError??'Подключение защищённого чата…',textAlign:TextAlign.center),
 if(safetyCode!=null)FilledButton(onPressed:preparing?null:verify,child:const Text('Сравнить код безопасности')),
 if(!preparing)TextButton(onPressed:prepare,child:const Text('Обновить ключи'))])),
 Expanded(child:ListView.builder(controller:scroll,reverse:true,padding:const EdgeInsets.all(16),itemCount:blocked?0:count,itemBuilder:(context,index){
   final i=count-index-1;
   final m=i>=messages.length?local[i-messages.length]:messages[i];
   return KeyedSubtree(key:ValueKey(m['client_id']??m['id']),child:messageBubble({ ...m,
     if(m['sender_id']==widget.uid && m['local']!=true && m['delivered'] is bool)'status':m['delivered']==true?'Доставлено':'Отправлено'},look));
 })),
 if(progress!=null)LinearProgressIndicator(value:progress==1?null:progress,semanticsLabel:'Загрузка файла'),
 SafeArea(top:false,child:Material(child:Row(children:[PopupMenuButton<String>(enabled:!sending&&verifiedRoster!=null,onSelected:(v)=>attach(v!='file',camera:v=='camera',capture:v=='voice'||v=='video'?v:null),tooltip:'Прикрепить файл',icon:const Icon(Icons.attach_file),itemBuilder:(_)=>[
 const PopupMenuItem(value:'photo',child:Text('Фото из галереи')),if(Platform.isAndroid||Platform.isWindows)const PopupMenuItem(value:'voice',child:Text('Голосовое сообщение')),if(Platform.isAndroid)const PopupMenuItem(value:'video',child:Text('Видеосообщение')),if(widget.prefs.cameraCapture&&Platform.isAndroid)const PopupMenuItem(value:'camera',child:Text('Сделать фото')),const PopupMenuItem(value:'file',child:Text('Видео, музыка или документ'))]),Expanded(child:Container(margin:const EdgeInsets.symmetric(vertical:6),decoration:BoxDecoration(color:composerColor,borderRadius:BorderRadius.circular(24)),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[if(look.showAi)NexAiButton(onPressed:draftReady&&!sending?editWithAi:null),Expanded(child:TextField(controller:input,enabled:draftReady&&!sending,maxLength:widget.prefs.textLimit,minLines:1,maxLines:5,style:TextStyle(color:composerText,fontFamily:look.family,fontSize:look.fontSize??widget.prefs.size),decoration:InputDecoration(hintText:'Сообщение',hintStyle:TextStyle(color:composerText.withValues(alpha:.65)),counterText:'',border:InputBorder.none,contentPadding:const EdgeInsets.symmetric(vertical:14,horizontal:4)),onSubmitted:(_)=>send())),if(Platform.isAndroid)NexDictationButton(onPressed:draftReady&&!sending?dictate:null,color:composerText)]))),if(look.showQuick)IconButton(tooltip:'Быстрые ответы',onPressed:draftReady?quickReplies:null,icon:const Icon(Icons.quickreply_outlined)),if(widget.prefs.premium)IconButton(tooltip:'NEXUS Premium эмодзи',onPressed:chooseEmoji,icon:const Icon(Icons.emoji_emotions_outlined)),Padding(padding:const EdgeInsets.only(right:6),child:IconButton.filled(onPressed:localPin==null||!draftReady?null:send,icon:const Icon(Icons.send)))])))
 ]));
 final content=Stack(children:[Positioned.fill(child:body),if(widget.prefs.frameMetrics&&!widget.embedded)Positioned(top:0,left:0,right:0,child:IgnorePointer(child:PerformanceOverlay.allEnabled()))]);
 return widget.embedded?Column(children:[bar,Expanded(child:content)]):Scaffold(appBar:bar,body:content);
 }
}
