import 'nex_style.dart';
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
 StreamSubscription<dynamic>? networkEvents;
 Object? networkHandle;
 bool systemSaver=false,metered=false;
 bool get saving=>prefs.saver || systemSaver;
 void routeEvent(dynamic event){
   if(!mounted || event is! Map)return;
   final m=outbox.connections.monitor,route=event['route'] as String?;
   final changed=m.route!=null && (route!=m.route || networkHandle!=event['generation']);
   if(!changed && route==m.route && systemSaver==(event['saver']==true) && metered==(event['metered']==true))return;
   networkHandle=event['generation'];m.route=route;systemSaver=event['saver']==true;metered=event['metered']==true;
   outbox.connections.configure(saving:saving,disconnected:route=='offline',routeChanged:changed);
   preferenceChanged();
   if(changed && foreground && route!='offline'){outbox.wake();if(showingList)unawaited(refresh());}
 }
 bool foreground=true;
 Stopwatch? openedChat;
 String? chatListResponse; DateTime? premiumChecked;
 List<dynamic> chats=[]; Map<String,dynamic>? selected; String? error; Timer? timer;
 bool loading=false, telegram=false, telegramOpened=false, aiOpened=false;
 int tab=0;
 bool searching=false;
 String query='';
 final searchController=TextEditingController();
 bool? _timerSaving,_timerActive;
 bool get aiTab=>tab==2;
 bool get showingList=>tab!=2&&!telegram&&(ModalRoute.of(context)?.isCurrent??true);
 void switchTab(int value){
   if(value==3){unawaited(settings());return;}
   if(value==tab)return;
   setState((){tab=value;selected=null;searching=false;query='';searchController.clear();if(value==2)aiOpened=true;});
   if(value!=2&&!telegram)unawaited(refresh());
 }
 void switchAccount(bool value){
   setState((){telegram=value;if(value)telegramOpened=true;tab=0;selected=null;searching=false;query='';searchController.clear();});
   if(!value)unawaited(refresh());
 }
 void toggleSearch(){
   setState((){searching=!searching;if(!searching){query='';searchController.clear();}});
 }
 bool matchesQuery(dynamic chat){
   final q=query.trim().toLowerCase().replaceFirst('@','');
   return q.isEmpty||[chat['title'],chat['username'],chat['bio']].any((v)=>v?.toString().toLowerCase().contains(q)??false);
 }
 late final ChatPrefs prefs;
 late final PlayBilling billing;
 late final NexE2ee e2ee;
 late final MultiE2ee multi;
 late final ChatOutbox outbox;
 final chatApiClient=http.Client();
 Future<void> registerDevice() async {final device=await multi.register('NEXCHAT / ${Platform.operatingSystem}');if(mounted&&foreground&&device['state']=='active')outbox.connections.warm();}
 Future<void> deviceSettings() async {await Navigator.push(context,MaterialPageRoute(builder:(_)=>DeviceSettings(multi:multi)));if(mounted)setState(()=>selected=null);}
 String folder='Все чаты';
 void preferenceChanged(){
   if(!mounted)return;
   final cm=outbox.connections;
   if(cm.saver!=saving)cm.configure(saving:saving,disconnected:cm.offline,routeChanged:false);
   outbox.media.pause(cm.offline||(!foreground&&saving));
   outbox.pauseTransfers(!foreground||cm.offline);
   final active=foreground&&!cm.offline;
   if(_timerActive!=active||_timerSaving!=saving){
     _timerActive=active;_timerSaving=saving;timer?.cancel();timer=null;
     if(active)timer=Timer.periodic(Duration(seconds:saving?30:15),(_){
       if(mounted&&showingList)unawaited(refresh());
     });
   }
   setState((){});
 }
 Map<String,String> get headers=>{'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'};
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);e2ee=NexE2ee(widget.profile['id'].toString());multi=MultiE2ee(e2ee,base,widget.token);outbox=ChatOutbox(multi);unawaited(outbox.media.start().catchError((Object _){}));unawaited(outbox.start().catchError((Object _){}));registerDevice().catchError((Object e){});prefs=ChatPrefs(widget.profile['id'].toString());billing=PlayBilling(prefs,base,widget.token);unawaited(billing.start());prefs.addListener(preferenceChanged);prefs.load().catchError((Object e){});if(Platform.isAndroid)networkEvents=const EventChannel('nexchat/network').receiveBroadcastStream().listen(routeEvent,onError:(Object _){});refresh();preferenceChanged();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
   if(state==AppLifecycleState.inactive)return;
   final active=state==AppLifecycleState.resumed;
   if(foreground==active)return;
   foreground=active;preferenceChanged();
   if(!active)outbox.connections.suspend();
   if(active){outbox.connections.resume();if(multi.device?['state']=='active')outbox.connections.warm();if(showingList)unawaited(refresh());outbox.wake();}
 }
 @override void dispose(){WidgetsBinding.instance.removeObserver(this);networkEvents?.cancel();timer?.cancel();searchController.dispose();chatApiClient.close();outbox.dispose();billing.dispose();prefs.removeListener(preferenceChanged);prefs.dispose();super.dispose();}
 Future<void> refresh() async {
 if(loading||!foreground||outbox.connections.offline)return;loading=true;
 try{final r=await chatApiClient.get(Uri.parse('$base/chats?include_saved=true'),headers:headers).timeout(const Duration(seconds:30));if(r.statusCode!=200)throw Exception();if(mounted&&(r.body!=chatListResponse||error!=null)){chatListResponse=r.body;setState((){chats=jsonDecode(r.body) as List;error=null;});prefs.recordDiagnostic('chats.ok');if(foreground&&!saving&&!metered&&showingList)unawaited(outbox.warmHistory(chats).then((_){if(mounted&&showingList)setState((){});}));}if(mounted&&(premiumChecked==null||DateTime.now().difference(premiumChecked!)>const Duration(minutes:2))){premiumChecked=DateTime.now();try{await refreshPremium(prefs,base,widget.token);}catch(_){if(mounted)prefs.updatePremium(null);}}}catch(_){if(mounted)setState((){error='Не удалось загрузить чаты';prefs.recordDiagnostic('chats.error');});}finally{loading=false;}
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
  await Navigator.push(context,ConversationRoute(instant:saving||MediaQuery.disableAnimationsOf(context),builder:(_)=>LiveChat(opened:openedChat,outbox:outbox,multi:multi,prefs:prefs,chat:chat,token:widget.token,uid:widget.profile['id'].toString(),storyReply:story['id'].toString())));
 }
 void open(Map<String,dynamic> chat){
   openedChat=ChatTiming.start();
   if(MediaQuery.sizeOf(context).width>=720){
     setState((){tab=0;telegram=false;selected=chat;});
   }else{
     Navigator.push(context,ConversationRoute(instant:saving||MediaQuery.disableAnimationsOf(context),builder:(_)=>LiveChat(opened:openedChat,outbox:outbox,multi:multi,prefs:prefs,chat:chat,token:widget.token,uid:widget.profile['id'].toString()))).then((_){if(mounted)setState((){});});
     // The existing chat list stays mounted; its normal timer and explicit
     // add/refresh actions update it, rather than a redundant request on pop.
   }
 }
 Future<void> debugReload() async {while(loading){await Future<void>.delayed(const Duration(milliseconds:100));if(!mounted)return;}await refresh();if(error!=null)throw StateError('Refresh failed');}
 Future<void> debugClear() async {if(!mounted)return;setState((){chats=[];chatListResponse=null;selected=null;});outbox.clearHistoryMemory();await ChatCache.clearAccount(widget.profile['id'].toString());await debugReload();}
 Future<void> settings() async {final updated=await Navigator.push<Map<String,dynamic>>(context,MaterialPageRoute(builder:(_)=>AccountSettings(monitor:outbox.connections.monitor,billing:billing,profile:widget.profile,token:widget.token,base:base,prefs:prefs,chats:chats,toggleTheme:widget.toggle,reloadChats:debugReload,clearChats:debugClear,addContact:add,openDevices:deviceSettings,allowLogout:true)));if(updated!=null&&mounted){if(updated['account_removed']==true||updated['logout']==true){await widget.logout();}else{setState(()=>widget.profile.addAll(updated));}}}
 Widget avatar(dynamic c)=>NexAvatar(c['title']?.toString()??'',photo:c['avatar'],saved:c['saved_chat']==true);
 Widget searchField()=>Padding(
   padding:const EdgeInsets.fromLTRB(16,4,16,8),
   child:TextField(controller:searchController,autofocus:true,onChanged:(v)=>setState(()=>query=v),
     decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'Поиск по имени или @username',
       suffixIcon:IconButton(tooltip:'Закрыть поиск',onPressed:toggleSearch,icon:const Icon(Icons.close)),
       border:OutlineInputBorder(borderRadius:BorderRadius.circular(22)),isDense:true)));
 Widget list(){
   final tabs=['Все чаты',...prefs.folders.keys,'Архив'];
   if(!tabs.contains(folder))folder='Все чаты';
   final shown=chats.where((c){
     final id=c['id'].toString();
     if(c['saved_chat']==true)return folder=='Все чаты'&&matchesQuery(c);
     return matchesQuery(c)&&(folder=='Архив'?prefs.archived.contains(id):!prefs.archived.contains(id)&&(folder=='Все чаты'||(prefs.folders[folder]?.contains(id)??false)));
   }).toList();
   int priority(dynamic c)=>c['saved_chat']==true?2:prefs.pinned.contains(c['id'].toString())?1:0;
   shown.sort((a,b)=>priority(b).compareTo(priority(a)));
   return Column(children:[
     if(searching)searchField(),
     if(!searching)StoryStrip(api:StoriesApi(ProfileApi(base,widget.token)),reply:replyToStory,saver:saving),
     SingleChildScrollView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
       for(final t in tabs)Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(avatar:t=='Архив'?const Icon(Icons.archive_outlined,size:18):null,label:Text(t),selected:folder==t,onSelected:(_)=>setState(()=>folder=t)))
     ])),
     if(error!=null)TextButton.icon(onPressed:refresh,icon:const Icon(Icons.refresh),label:Text(error!)),
     Expanded(child:RefreshIndicator(onRefresh:refresh,child:ListView.builder(
       physics:const AlwaysScrollableScrollPhysics(),
       padding:const EdgeInsets.only(bottom:80),
       itemCount:shown.isEmpty?1:shown.length,
       itemBuilder:(context,index){
         if(shown.isEmpty&&chatListResponse==null&&error==null)return const LinearProgressIndicator();
         if(shown.isEmpty)return Padding(padding:const EdgeInsets.all(28),child:Column(children:[
           const Icon(Icons.chat_bubble_outline,size:40),const SizedBox(height:12),
           Text(searching?'Ничего не найдено':'Пока нет чатов'),
           if(!searching)TextButton(onPressed:add,child:const Text('Начать переписку'))
         ]));
         final c=shown[index];
         final recent=c['secret']==true?null:outbox.lastPreview(c['id'].toString());
         final instant=DateTime.tryParse(recent?['created_at']?.toString()??'')?.toLocal();
         final pinned=c['saved_chat']==true||prefs.pinned.contains(c['id'].toString());
         return Dismissible(key:ValueKey(c['id']),direction:c['saved_chat']==true?DismissDirection.none:DismissDirection.endToStart,
           confirmDismiss:(_)async{prefs.applySwipe(c['id'].toString());return false;},
           background:Container(color:prefs.accent,alignment:Alignment.centerRight,padding:const EdgeInsets.all(16),child:Icon(prefs.swipe=='archive'?Icons.archive:Icons.push_pin,color:Colors.white)),
           child:ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:16,vertical:3),
             dense:prefs.compact,leading:avatar(c),
             title:Text("${c['secret']==true?'🔒 ':''}${c['title']}",maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontWeight:prefs.bold?FontWeight.w800:FontWeight.w600)),
             selected:selected?['id']==c['id'],selectedTileColor:Theme.of(context).colorScheme.primaryContainer,
             subtitle:Text(recent?['body']?.toString()??(c['saved_chat']==true?'Ваши сообщения и файлы':'@${c['username']??''}'),maxLines:prefs.three?2:1,overflow:TextOverflow.ellipsis),
             trailing:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.end,children:[
               if(instant!=null)Text(DateUtils.isSameDay(DateTime.now(),instant)?MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(instant),alwaysUse24HourFormat:true):MaterialLocalizations.of(context).formatShortDate(instant),style:Theme.of(context).textTheme.labelSmall),
               if(pinned)const Icon(Icons.push_pin_rounded,size:16)
             ]),
             onTap:()=>open(Map<String,dynamic>.from(c))));
       })))
   ]);
 }
 Widget contacts(){
   final peers=<String,dynamic>{};
   for(final c in chats){
     final peer=c['peer_id'];
     if(peer!=null&&c['secret']!=true&&c['saved_chat']!=true&&matchesQuery(c))peers[peer.toString()]=c;
   }
   final rows=peers.values.toList()..sort((a,b)=>a['title'].toString().toLowerCase().compareTo(b['title'].toString().toLowerCase()));
   return Column(children:[
     if(searching)searchField(),
     ListTile(leading:const CircleAvatar(radius:25,child:Icon(Icons.person_add_alt_1)),title:const Text('Добавить контакт'),subtitle:const Text('Найти по @username'),onTap:add),
     const Divider(height:1),
     Expanded(child:RefreshIndicator(onRefresh:refresh,child:ListView.builder(physics:const AlwaysScrollableScrollPhysics(),itemCount:rows.isEmpty?1:rows.length,itemBuilder:(context,i){
       if(rows.isEmpty)return const Padding(padding:EdgeInsets.all(24),child:Center(child:Text('Нет собеседников')));
       final c=rows[i];
       return ListTile(leading:avatar(c),title:Text(c['title'].toString()),subtitle:Text('@${c['username']??''}'),trailing:const Icon(Icons.chevron_right),onTap:()=>open(Map<String,dynamic>.from(c)));
     })))
   ]);
 }
 Widget chatPage(){

   if(MediaQuery.sizeOf(context).width<720)return list();
   return Row(children:[SizedBox(width:320,child:list()),const VerticalDivider(width:1),Expanded(child:selected==null?const Center(child:Text('Выберите чат')):LiveChat(opened:openedChat,outbox:outbox,multi:multi,prefs:prefs,key:ValueKey(selected!['id']),chat:selected!,token:widget.token,uid:widget.profile['id'].toString(),embedded:true))]);
 }
 Widget navButton(int index,IconData icon,String text){
   final active=tab==index;
   final color=active?Theme.of(context).colorScheme.primary:Theme.of(context).colorScheme.onSurfaceVariant;
   return Expanded(child:TextButton(onPressed:()=>switchTab(index),style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:9,horizontal:2)),child:Column(mainAxisSize:MainAxisSize.min,children:[
     AnimatedContainer(duration:Duration(milliseconds:saving?0:140),curve:Curves.easeOut,
       padding:const EdgeInsets.symmetric(horizontal:17,vertical:3),
       decoration:BoxDecoration(color:active?Theme.of(context).colorScheme.primaryContainer:Colors.transparent,borderRadius:BorderRadius.circular(18)),
       child:Icon(icon,color:color,size:22)),const SizedBox(height:3),
     Text(text,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:11,color:color,fontWeight:active?FontWeight.w600:FontWeight.normal))
   ])));
 }
 @override Widget build(BuildContext context){
   final title=aiTab?'NEX AI':tab==1?'Контакты':telegram?'Telegram':'NEXCHAT';
   return Scaffold(
     appBar:AppBar(title:tab==0?PopupMenuButton<bool>(
       tooltip:'Выбрать аккаунт',onSelected:switchAccount,itemBuilder:(_)=>[
         for(final tg in [false,true])PopupMenuItem(value:tg,child:Row(children:[
           if(tg)const Icon(Icons.send_rounded)else const NexMark(size:26),const SizedBox(width:12),
           Expanded(child:Text(tg?'Telegram аккаунт':'NEX аккаунт')),if(tg==telegram)const Icon(Icons.check_rounded)
         ]))],
       child:Row(mainAxisSize:MainAxisSize.min,children:[if(!telegram)...[const NexMark(size:30),const SizedBox(width:10)],Flexible(child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis)),const Icon(Icons.keyboard_arrow_down_rounded)])):Text(title),
       actions:[if(!aiTab&&!telegram)IconButton(onPressed:toggleSearch,tooltip:'Поиск',icon:Icon(searching?Icons.close:Icons.search))]),
     body:Stack(children:[
       Positioned.fill(child:IndexedStack(index:aiTab?1:telegram?2:0,children:[
         aiTab||telegram?const SizedBox.shrink():tab==1?contacts():chatPage(),
         if(aiOpened)NexAiChat(api:ProfileApi(base,widget.token))else const SizedBox.shrink(),
         if(telegramOpened)TelegramAccount(key:ValueKey(widget.profile['id']),uid:widget.profile['id'].toString(),active:telegram&&!aiTab,contactsOnly:telegram&&tab==1,route:outbox.connections.monitor.route)else const SizedBox.shrink()
       ])),
       if(prefs.frameMetrics)Positioned(left:0,right:0,top:0,child:IgnorePointer(child:PerformanceOverlay.allEnabled()))
     ]),
     bottomNavigationBar:SafeArea(top:false,child:Material(child:Column(mainAxisSize:MainAxisSize.min,children:[
       const Divider(height:1),
       Row(children:[navButton(0,Icons.chat_bubble_outline,'Чаты'),navButton(1,Icons.people_outline,'Контакты'),navButton(2,Icons.auto_awesome,'NEX AI'),navButton(3,Icons.settings,'Настройки')])
     ]))),
     floatingActionButton:tab==0&&!telegram?FloatingActionButton(onPressed:add,tooltip:'Новый чат',child:const Icon(Icons.edit)):null
   );
 }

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
 final optimistic=<String,ChatRow>{};
 Timer? typingIdle,peerTypingExpiry;
 DateTime? lastTyping;
 bool peerTyping=false;
 void typingChanged(String text){
   if(disposed||!foreground||verifiedRoster==null||!connected||secret||savedChat)return;
   if(text.trim().isEmpty){stopTyping();return;}
   final now=DateTime.now();
   if(lastTyping==null||now.difference(lastTyping!)>=const Duration(seconds:4)){
     subscription?.typing(true);lastTyping=now;
   }
   typingIdle?.cancel();
   typingIdle=Timer(const Duration(seconds:5),stopTyping);
 }
 void stopTyping(){
   typingIdle?.cancel();typingIdle=null;
   if(lastTyping!=null){subscription?.typing(false);lastTyping=null;}
 }
 void showPeerTyping(bool active){
   if(!mounted||disposed||!foreground||verifiedRoster==null||secret||savedChat)return;
   peerTypingExpiry?.cancel();
   if(peerTyping!=active)setState(()=>peerTyping=active);
   if(active)peerTypingExpiry=Timer(const Duration(seconds:6),(){
     if(mounted&&!disposed&&peerTyping)setState(()=>peerTyping=false);
   });
 }
 final wire=<String,ChatRow>{};
 final decoded=<String,ChatRow>{};
 final rowVersions=<String,String>{};
 String? resumeKeys;
 final older=<ChatRow>[];
 final scroll=ScrollController();
 List<String> window=[];
 bool hasOlder=false,loadingOlder=false,hasSnapshot=false,persisting=false;
 final deliveryPending=<String>{};
 bool accessDenied=false,resolvedSecret=false;
 bool get secret=>resolvedSecret || widget.chat['secret']==true;
 bool get savedChat=>widget.chat['saved_chat']==true;
 String? localPin;
 String? previewPin;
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
       setState((){previewPin=pin;messages=rows;});if(rows.isNotEmpty)ChatTiming.painted('cached_history',widget.opened);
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
     if(disposed||verifiedRoster!=roster||messages.isEmpty||messages.first['id']!=first)return;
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
 // Server rows are replaced, never mutated, on a delta. Weak keys allow
 // evicted or hidden rows to disappear without retaining their callbacks.
 Expando<Widget> _rendered=Expando<Widget>();
 @override void didChangeDependencies(){
   super.didChangeDependencies();
   _rendered=Expando<Widget>();
 }
 void appearanceChanged(){if(mounted&&!disposed)setState(()=>_rendered=Expando<Widget>());}
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);ChatTiming.painted('chat_frame',widget.opened);widget.prefs.addListener(appearanceChanged);draft=ChatDraft(widget.uid,chatId);cache=secret?ChatCache(widget.uid,chatId):widget.outbox.historyCache(chatId);scroll.addListener(scrollChanged);
 widget.outbox.addListener(observeQueue);
 receipts=widget.outbox.acknowledgements.stream.listen((row){if(disposed||row['chat']!=chatId)return;
   if(!messages.any((m)=>m['client_id']==row['id']))setState(()=>accepted[row['id']]=row);});
 if(!secret){
   final preview=cache.peek();
   if(preview!=null){previewPin=preview.pin;messages=preview.rows;ChatTiming.painted('cached_history',widget.opened);}
 }
 unawaited(restoreDraft());
 if(messages.isEmpty)unawaited(restoreCache());
 unawaited(prepare());
 }
 Future<void> prepare() async {
 if(preparing||disposed||!foreground)return;
 setState((){preparing=true;keyError=null;verifiedRoster=null;localPin=null;candidateRoster=null;safetyCode=null;connected=false;});
 stopTyping();showPeerTyping(false);peerTyping=false;peerTypingExpiry?.cancel();
 replyBaseline=false;generation++;retry?.cancel();subscription?.close();subscription=null;
 try{
  final device=widget.multi.device?['state']=='active'?widget.multi.device!:await widget.multi.register('NEXCHAT / ${Platform.operatingSystem}');
  if(device['state']!='active')throw StateError('Не удалось активировать устройство. Обновите приложение или повторите вход.');
  widget.outbox.connections.warm();
  final roster=await widget.multi.roster(chatId);
  if(roster.any((d)=>d['chat_secret']==true))resolvedSecret=true;
  if(savedChat){
    if(!roster.every((d)=>d['chat_saved']==true&&d['user_id']==widget.uid))throw StateError('Неверные устройства Избранного');
  }else if(roster.any((d)=>d['chat_saved']==true)){
    throw StateError('Неверный тип чата');
  }
  final expected=widget.chat['peer_id']?.toString();
  if(expected!=null&&roster.any((d)=>d['user_id']!=widget.uid&&d['user_id']!=expected))throw StateError('Участник изменился');
  final fingerprintFuture=widget.multi.fingerprint(chatId,roster);
  final previousFuture=MultiE2ee.storage.read(key:widget.multi.pinKey(chatId));
  final trusted=await widget.multi.establish(chatId,roster,secret:secret);
  final fingerprint=await fingerprintFuture;
  final previous=await previousFuture;
  if(!mounted||disposed)return;
  accessDenied=false;
  final stalePin=previewPin!=null&&previewPin!=fingerprint;
  setState((){if(stalePin){messages=[];older.clear();decoded.clear();wire.clear();rowVersions.clear();resumeKeys=null;window=[];hasSnapshot=false;}candidateRoster=roster;safetyCode=fingerprint;verifiedRoster=trusted?roster:null;localPin=trusted?fingerprint:null;
    if(!trusted){messages=[];older.clear();decoded.clear();wire.clear();rowVersions.clear();resumeKeys=null;window=[];keyError=previous==null?'Сверьте код секретного чата с собеседником.':'Состав устройств изменился. Перед отправкой сверьте новый код с собеседником.';}});
  if(!trusted){cache.clearWindow();previewPin=null;if(!secret)await cache.save(fingerprint,[]);}
  if(trusted && !disposed){
    previewPin=fingerprint;
    if(!secret&&!widget.outbox.connections.saver&&wire.isEmpty){
      final warm=cache.resume(fingerprint);
      if(warm!=null){
        wire.addAll(warm.wire);decoded.addAll(warm.decoded);
        rowVersions.addAll(warm.versions);resumeKeys=fingerprint;
      }
    }
    widget.outbox.rememberRoster(chatId,roster);widget.outbox.wake();unawaited(connect());
  }
 }catch(e){if(mounted&&!disposed){
    accessDenied=e is DeviceAccessException && [401,403,404].contains(e.status);
    setState((){keyError=e.toString();if(accessDenied){localPin=null;messages=[];older.clear();decoded.clear();wire.clear();rowVersions.clear();resumeKeys=null;}});
    if(accessDenied){cache.clearWindow();previewPin=null;unawaited(cache.save('',[]).catchError((Object _){}));}
    if(!accessDenied && !secret && !savedChat && widget.chat['peer_id']!=null && verifiedRoster==null && messages.isEmpty){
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
    ()=>reconnect(attempt), onTyping:(active){if(attempt==generation)showPeerTyping(active);}, resumeKeys:resumeKeys==safetyCode?resumeKeys:null,
    versions:resumeKeys==safetyCode?rowVersions:const <String,String>{});
 }catch(_){reconnect(attempt);}
 }
 Future<void> receive(dynamic event,int attempt) async{
 final roster=verifiedRoster;
 if(roster==null||disposed||attempt!=generation)return;
 try{
  final frame=event;
  final List rows;
  final List<String> ids;
  if(frame is Map && frame['type']=='window'){
    if(frame['keys']!=safetyCode){
      setState((){verifiedRoster=null;localPin=null;connected=false;messages=[];hasSnapshot=false;peerTyping=false;keyError='Обновляем ключи устройств…';});
      cache.clearWindow();previewPin=null;rowVersions.clear();resumeKeys=null;wire.clear();decoded.clear();older.clear();window=[];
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
  final clear=changed.isEmpty?const <ChatRow>[]:await decodePage(changed,roster);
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
      if(version==null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(version)){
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
  if(!secret && localPin!=null){
    previewPin=localPin;
    if(!widget.outbox.connections.saver&&resumeKeys==localPin){
      // Only rows that survived duplicate checking can enter the resume cache.
      final safeIds=page.where((r)=>r['verified']==true).map((r)=>r['id']).toSet();
      cache.rememberWindow(localPin!,wire,decoded,Map.of(rowVersions)..removeWhere((id,_)=>!safeIds.contains(id)));
    }else{cache.clearWindow();}
    unawaited(cache.save(localPin!,page).catchError((Object _){}));
  }
  if(!hasOlder||older.isEmpty)ChatTiming.painted('history_synced',widget.opened);
  if(frame is Map){
    final incoming=page.where((m)=>m['sender_id']!=widget.uid && m['verified']==true && m['delivered']==false).map((m)=>m['id']).toList();
    if(incoming.isNotEmpty)unawaited(deliver(incoming));
  }
  scheduleExpiry();unawaited(maybeReply(page));widget.outbox.wake();
 }catch(_){if(!disposed&&attempt==generation){
   cache.clearWindow();rowVersions.clear();resumeKeys=null;wire.clear();decoded.clear();window=[];
   subscription?.close();subscription=null;reconnect(attempt);
 }}
 }
 Future<void> deliver(List<dynamic> ids)async{
   final batch=ids.whereType<String>().where(deliveryPending.add).toList();
   if(batch.isEmpty)return;
   try{
     for(var attempt=0;attempt<3&&!disposed&&foreground;attempt++){
       try{
         final r=await client.post(Uri.parse('$base$path/delivered'),headers:headers,body:jsonEncode({'ids':batch})).timeout(const Duration(seconds:15));
         if(r.statusCode==200||[401,403,404].contains(r.statusCode))return;
       }catch(_){}
       if(attempt<2)await Future<void>.delayed(Duration(seconds:1<<attempt));
     }
   }finally{deliveryPending.removeAll(batch);}
 }
 Future<List<Map<String,dynamic>>> decodePage(List rows,List<Map<String,dynamic>> roster) async {
 final clear=<Map<String,dynamic>>[];
 Future<Future<String> Function(String,String)>? opener;
 final peer=widget.chat['peer_id']?.toString()??roster.where((d)=>d['user_id']!=widget.uid).firstOrNull?['user_id']?.toString();
 final nonces=<String>{};
 for(final item in rows){
  if(disposed)break;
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
   if(savedChat)return;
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
   final chat=chatId,queue=widget.outbox.media;
   try {
     if(capture!=null){
       await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>MessageCapture(
         prefs:widget.prefs,video:capture=='video',send:(recording)=>queue.enqueue(chat,recording.name,recording.bytes))));
       return;
     }
     XFile? chosen;
     if(photo){
       chosen=await ImagePicker().pickImage(source:camera?ImageSource.camera:ImageSource.gallery,maxWidth:widget.outbox.connections.saver?1280:1920,maxHeight:widget.outbox.connections.saver?1280:1920,imageQuality:widget.outbox.connections.saver?68:80);
     }else{
       final pick=await FilePicker.platform.pickFiles(withData:false);
       if(pick!=null)chosen=pick.xFiles.single;
     }
     if(camera)widget.prefs.recordDiagnostic('camera.test');
     if(!mounted||chosen==null)return;
     if(await chosen.length()>maxAttachmentBytes)throw const FormatException('Лимит файла — 8 МиБ');
     final bytes=await boundedRead(chosen.openRead(),maxAttachmentBytes);
     await queue.enqueue(chat,chosen.name,bytes);
   }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Вложение не отправлено. $e')));}
   finally{if(mounted)setState(()=>sending=false);}
 }
 Widget uploadStatus(){
   final queue=widget.outbox.media;
   return AnimatedBuilder(animation:queue,builder:(_,child){
     if(!queue.has(chatId))return const SizedBox.shrink();
     if(queue.failed(chatId))return Wrap(crossAxisAlignment:WrapCrossAlignment.center,children:[
       const Text('Вложение не отправлено'),
       TextButton(onPressed:()=>queue.retry(chatId),child:const Text('Повторить')),
       TextButton(onPressed:()=>queue.discard(chatId),child:const Text('Отменить загрузку')),
     ]);
     final sent=queue.progress(chatId);
     return Row(children:[Expanded(child:LinearProgressIndicator(value:sent,semanticsLabel:'Отправка файла')),
       Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:4),child:Text(sent==null?'Шифрование…':'${(sent*100).floor()} %'))]);
   });
 }
 void mediaProgress(double value){if(mounted && (progress==null || value==1 || (progress!-value).abs()>=.025))setState(()=>progress=value);}
 Future<void> download(Map<String,dynamic> message) async {
   final file=message['file'] as PrivateAttachment?;
   if(file==null || sending)return;
   setState(()=>sending=true);
   final client=HttpClient()..connectionTimeout=const Duration(seconds:20);
   transfer=client;
   try{
     final uri=Uri.parse('$base$path/messages/${message['id']}/attachment');
     final bytes=await downloadMedia(client,uri,widget.token,file.size+28,()=>disposed,
         (n,d)=>widget.outbox.connections.monitor.transfer(n,d,upload:false),mediaProgress);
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
   finally{client.close(force:true);transfer=null;if(mounted)setState((){sending=false;progress=null;});}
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
       cache.clearWindow();if(!secret&&localPin!=null)await cache.save(localPin!,messages);
     }
   }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось изменить сообщение')));}
 }
 void reconnect(int attempt){
 if(!mounted||disposed||!foreground||attempt!=generation||verifiedRoster==null)return;
 stopTyping();peerTypingExpiry?.cancel();
 setState((){connected=false;peerTyping=false;});scheduleReconnect(connect);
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
 if(body.isEmpty||persisting||pin==null||verifiedRoster==null||disposed)return;
 if(utf8.encode(body).length>widget.prefs.textLimit){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Сообщение слишком длинное')));return;}
 final timer=ChatTiming.start(),id=widget.multi.newId(),now=DateTime.now().toUtc();
 stopTyping();
 setState((){persisting=true;optimistic[id]={'id':id,'chat':chatId,'body':body,'pin':pin,'created_at':now.toIso8601String()};});
 ChatTiming.painted('queued_frame',timer);
 try{
   await widget.outbox.enqueue(chatId,body,id,pin,composedAt:now);
   if(!disposed){if(input.text==original){input.clear();persistDraft();}}
 }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось сохранить сообщение в очереди')));}
 finally{if(mounted&&!disposed){setState((){optimistic.remove(id);persisting=false;});}else{persisting=false;}}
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
   else{stopTyping();peerTypingExpiry?.cancel();peerTyping=false;generation++;retry?.cancel();subscription?.close();subscription=null;connected=false;persistDraft();}
 }
 @override void dispose(){stopTyping();peerTypingExpiry?.cancel();disposed=true;WidgetsBinding.instance.removeObserver(this);expiry?.cancel();client.close();receipts?.cancel();widget.outbox.removeListener(observeQueue);scroll.dispose();widget.prefs.removeListener(appearanceChanged);transfer?.close(force:true);persistDraft();generation++;retry?.cancel();subscription?.close();input.dispose();verifiedRoster=null;messages.clear();super.dispose();}
 Widget messageBubble(Map<String,dynamic> m,ChatLook look){
  final own=m['sender_id']==widget.uid,prefs=widget.prefs;
  final defaultIncoming=!own&&look.incoming==null&&prefs.wall==0&&look.background==null&&prefs.customBackground==null;
  final textColor=defaultIncoming?Theme.of(context).colorScheme.onSurface:look.textColor(own,prefs.accent,prefs.bubbleGradient);
  final radius=Radius.circular(look.radius??prefs.radius);
  final tip=Radius.circular(radius.x*.3);
  final time=DateTime.tryParse(m['created_at']?.toString()??'')?.toLocal();
  final timeLabel=look.timestamps&&time!=null?Text(MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(time),alwaysUse24HourFormat:true),style:TextStyle(color:textColor.withValues(alpha:.8),fontSize:11)):null;
  final style=TextStyle(color:textColor,fontSize:look.fontSize??prefs.size,fontFamily:look.family,fontWeight:prefs.bold?FontWeight.bold:FontWeight.normal);
  final label=m['file']==null?m['body'].toString():isRecordedVoice((m['file'] as PrivateAttachment).name)?'🎙 Голосовое сообщение · Воспроизвести':isRecordedVideo((m['file'] as PrivateAttachment).name)?'🎥 Видеосообщение · Открыть':'📎 ${m["body"]} · Скачать';
  return GestureDetector(onTap:m['file']!=null?()=>download(m):null,onLongPress:m['local']==true?null:()=>messageMenu(m),onSecondaryTap:m['local']==true?null:()=>messageMenu(m),child:Align(alignment:own?Alignment.centerRight:Alignment.centerLeft,child:Container(constraints:const BoxConstraints(maxWidth:420),margin:EdgeInsets.all(look.spacing),padding:EdgeInsets.all(prefs.compact?8:12),decoration:BoxDecoration(color:defaultIncoming?Theme.of(context).colorScheme.surface:look.bubble(own,prefs.accent),gradient:own?look.gradient(prefs.accent,prefs.bubbleGradient):null,borderRadius:BorderRadius.only(topLeft:radius,topRight:radius,bottomLeft:own?radius:tip,bottomRight:own?tip:radius)),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.end,children:[
    if(label.contains('.')||label.contains('://'))
      NexLinkText(label,account:widget.uid,style:style)
    else Text(label,style:style),
    if(m['legacy']==true)Text('Архив E2EE v1',style:TextStyle(color:textColor,fontSize:11)),

    if(m['error']!=null)TextButton(onPressed:verifiedRoster==null?null:()=>widget.outbox.retryItem(m['id'],localPin!),child:const Text('Повторить')),
    if(own&&m['status']!=null)
      Wrap(spacing:6,alignment:WrapAlignment.end,children:[
        if(timeLabel!=null)timeLabel,
        Text(m['status'] as String,style:TextStyle(color:textColor,fontSize:11))
      ])
    else if(timeLabel!=null)timeLabel
  ]))));
 }
 @override Widget build(BuildContext context){
 final look=widget.prefs.lookFor(chatId);
 final composerColor=look.composer==null?Theme.of(context).colorScheme.surfaceContainerLow:Color(look.composer!);
 final composerText=ThemeData.estimateBrightnessForColor(composerColor)==Brightness.dark?Colors.white:Colors.black;
 final compactHeader=MediaQuery.sizeOf(context).width<(widget.embedded?1000:480);
 final bar=AppBar(
   automaticallyImplyLeading:!widget.embedded,
   title:InkWell(onTap:savedChat?null:openContact,child:Row(children:[
     if(MediaQuery.sizeOf(context).width>=355)...[
       NexAvatar(widget.chat['title'].toString(),photo:widget.chat['avatar'],saved:savedChat,radius:18),
       const SizedBox(width:9),
     ],
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
       Text(widget.chat['title'].toString(),maxLines:1,overflow:TextOverflow.ellipsis),
       Text(peerTyping&&connected&&verifiedRoster!=null?'печатает…':verifiedRoster==null?'Подключение E2EE…':connected?(savedChat?'Личное зашифрованное хранилище':secret?'Секретный чат · ключи сверены':'E2EE'):'E2EE · подключение…',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12)),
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
             case 'search': openHistory(HistoryView.search); break;
             case 'saved': openHistory(HistoryView.saved); break;
             case 'pinned': openHistory(HistoryView.pinned); break;
           }
         },
         itemBuilder:(_)=>[
           const PopupMenuItem(value:'appearance',child:Text('Оформление этого чата')),
           if(verifiedRoster!=null)...const [
             PopupMenuItem(value:'search',child:Text('Поиск в переписке')),
             PopupMenuItem(value:'saved',child:Text('Избранные сообщения')),
             PopupMenuItem(value:'pinned',child:Text('Закреплённые сообщения')),
           ],
         ],
       )
     else ...[
       IconButton(tooltip:'Оформление этого чата',onPressed:()=>widget.prefs.openAppearance(context,chatId),icon:const Icon(Icons.palette_outlined)),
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
 final pending=<String,ChatRow>{...optimistic,for(final r in widget.outbox.items.where((i)=>i['chat']==chatId))r['id']:r,...accepted}.values;
 final received=pending.isEmpty?const <dynamic>{}:messages.map((r)=>r['client_id']).toSet();
 final local=pending.where((r)=>!received.contains(r['id'])).map((r)=><String,dynamic>{...r,'local':true,'sender_id':widget.uid,
   'status':r['error']??(r['server_id']==null?'В очереди':savedChat?'Сохранено':'Отправлено')}).toList();
 final count=messages.length+local.length;
 final background=widget.prefs.background(chatId);
 body=Container(decoration:widget.prefs.wall==0&&widget.prefs.customBackground==null&&look.background==null&&background.image==null?
   BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerLow):background,child:Column(children:[
 if(verifiedRoster==null && (keyError!=null || blocked))Padding(padding:const EdgeInsets.all(8),child:Column(children:[
 Text(keyError??'Подключение защищённого чата…',textAlign:TextAlign.center),
 if(safetyCode!=null)FilledButton(onPressed:preparing?null:verify,child:const Text('Сравнить код безопасности')),
 if(!preparing)TextButton(onPressed:prepare,child:const Text('Обновить ключи'))])),
 Expanded(child:ListView.builder(controller:scroll,reverse:true,scrollCacheExtent:const ScrollCacheExtent.pixels(72),padding:const EdgeInsets.symmetric(horizontal:9,vertical:12),itemCount:blocked?0:count,itemBuilder:(context,index){
   final i=count-index-1;
   final m=i>=messages.length?local[i-messages.length]:messages[i];
   if(m['local']==true)return KeyedSubtree(key:ValueKey(m['id']),child:messageBubble(m,look));
   return _rendered[m]??=KeyedSubtree(key:ValueKey(m['client_id']??m['id']),child:messageBubble({ ...m,
     if(m['sender_id']==widget.uid && m['delivered'] is bool)'status':savedChat?'Сохранено':m['delivered']==true?'Доставлено':'Отправлено'},look));
 })),
 uploadStatus(),
 if(progress!=null)LinearProgressIndicator(value:progress==1?null:progress,semanticsLabel:'Загрузка файла'),
 SafeArea(top:false,child:Material(child:Row(children:[PopupMenuButton<String>(enabled:!sending&&verifiedRoster!=null,onSelected:(v)=>attach(v!='file',camera:v=='camera',capture:v=='voice'||v=='video'?v:null),tooltip:'Прикрепить файл',icon:const Icon(Icons.attach_file),itemBuilder:(_)=>[
 const PopupMenuItem(value:'photo',child:ListTile(leading:Icon(Icons.photo_outlined),title:Text('Фото из галереи'))),if(Platform.isAndroid||Platform.isWindows)const PopupMenuItem(value:'voice',child:ListTile(leading:Icon(Icons.mic_none),title:Text('Голосовое сообщение'))),if(Platform.isAndroid)const PopupMenuItem(value:'video',child:ListTile(leading:Icon(Icons.videocam_outlined),title:Text('Видеосообщение'))),if(widget.prefs.cameraCapture&&Platform.isAndroid)const PopupMenuItem(value:'camera',child:ListTile(leading:Icon(Icons.photo_camera_outlined),title:Text('Сделать фото'))),const PopupMenuItem(value:'file',child:ListTile(leading:Icon(Icons.description_outlined),title:Text('Видео, музыка или документ')))]),Expanded(child:Container(margin:const EdgeInsets.symmetric(vertical:6),decoration:BoxDecoration(color:composerColor,borderRadius:BorderRadius.circular(24)),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[if(look.showAi)NexAiButton(onPressed:draftReady&&!sending?editWithAi:null),Expanded(child:TextField(controller:input,enabled:draftReady&&!sending,maxLength:widget.prefs.textLimit,minLines:1,maxLines:5,style:TextStyle(color:composerText,fontFamily:look.family,fontSize:look.fontSize??widget.prefs.size),decoration:InputDecoration(filled:false,hintText:'Сообщение',hintStyle:TextStyle(color:composerText.withValues(alpha:.65)),counterText:'',border:InputBorder.none,contentPadding:const EdgeInsets.symmetric(vertical:14,horizontal:4)),onChanged:typingChanged,onSubmitted:(_)=>send())),if(Platform.isAndroid)NexDictationButton(onPressed:draftReady&&!sending?dictate:null,color:composerText)]))),if(look.showQuick)IconButton(tooltip:'Быстрые ответы',onPressed:draftReady?quickReplies:null,icon:const Icon(Icons.quickreply_outlined)),if(widget.prefs.premium)IconButton(tooltip:'NEXUS Premium эмодзи',onPressed:chooseEmoji,icon:const Icon(Icons.emoji_emotions_outlined)),Padding(padding:const EdgeInsets.only(right:6),child:IconButton.filled(onPressed:localPin==null||verifiedRoster==null||!draftReady||persisting?null:send,icon:const Icon(Icons.send)))])))
 ]));
 final content=Stack(children:[Positioned.fill(child:body),if(widget.prefs.frameMetrics&&!widget.embedded)Positioned(top:0,left:0,right:0,child:IgnorePointer(child:PerformanceOverlay.allEnabled()))]);
 return widget.embedded?Column(children:[bar,Expanded(child:content)]):Scaffold(appBar:bar,body:content);
 }
}
