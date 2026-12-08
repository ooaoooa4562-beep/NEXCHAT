import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'secure_store.dart';
import 'telegram_native.dart';
import 'nex_browser.dart';
import 'nex_ai.dart';
import 'nex_dictation.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:video_player/video_player.dart';

typedef J = Map<String,dynamic>;
J? obj(dynamic value)=>value is Map?Map<String,dynamic>.from(value):null;
String kind(dynamic value)=>obj(value)?['@type']?.toString()??'';
String formatted(dynamic value)=>obj(value)?['text']?.toString()??'';
J textContent(String text)=>{'@type':'formattedText','text':text,'entities':[]};

/// Experimental, direct Telegram connection, completely separate from NEXCHAT.
class TelegramAccount extends StatefulWidget {
  final String uid;
  final bool contactsOnly;
  final String? route;
  const TelegramAccount({super.key,required this.uid,this.contactsOnly=false,this.route});
  static const apiId=int.fromEnvironment('TELEGRAM_API_ID');
  static const apiHash=String.fromEnvironment('TELEGRAM_API_HASH');
  @override State<TelegramAccount> createState()=>_TelegramAccountState();
}
class _TelegramAccountState extends State<TelegramAccount> with WidgetsBindingObserver {
  static final Map<String,Future<void>> _closing={};
  static const store=SecureStore();
  final input=TextEditingController(),composer=TextEditingController(),search=TextEditingController();
  TelegramClient? client;
  StreamSubscription<J>? subscription;
  String stage='',error='',connection='';
  final activeStories=<int,J>{};
  String? directory,key,qr;
  bool busy=false,loadingChats=false,loadingHistory=false,starting=false;
  int? selected;
  final chats=<int,J>{};
  final messages=<int,J>{};
  final List<int> order=[];
  int historyVersion=0;
  int? selfId;
  final users=<int,J>{}, groups=<int,J>{};
  final contactIds=<int>{};
  List<int>? found;
  bool archive=false,foreground=true;
  String? typing;
  Timer? searchDelay,typingExpiry;
  int searchVersion=0;
  DateTime? lastTyping;
  String get listType=>archive?'chatListArchive':'chatListMain';
  @override void didUpdateWidget(TelegramAccount old){
    super.didUpdateWidget(old);
    if(old.route!=widget.route&&ready)unawaited(networkPolicy());
    if(old.contactsOnly!=widget.contactsOnly){searchVersion++;searchDelay?.cancel();search.clear();found=null;if(selected!=null)unawaited(closeChat());}
  }
  Future<void> networkPolicy()async{
    try{
      final type=switch(widget.route){'offline'=>'networkTypeNone','Wi-Fi'=>'networkTypeWiFi','Мобильная сеть'=>'networkTypeMobile',_=>'networkTypeOther'};
      if(widget.route!=null)await call('setNetworkType',{'type':{'@type':type}});
      await call('setOption',{'name':'online','value':{'@type':'optionValueBoolean','value':foreground}});
    }catch(e){if(mounted&&ready)report(e);}
  }
  @override void didChangeAppLifecycleState(AppLifecycleState s){
    if(s==AppLifecycleState.inactive)return;
    foreground=s==AppLifecycleState.resumed;
    if(ready)unawaited(networkPolicy());
  }
  Future<void> directorySync()async{
    try{
      final me=await call('getMe');
      final saved=await call('createPrivateChat',{'user_id':me['id'],'force':false});
      final contacts=await call('getContacts');
      if(mounted)setState((){selfId=me['id'];chats[saved['id']]=saved;contactIds..clear()..addAll((contacts['user_ids'] as List).cast<int>());});
    }catch(e){report(e);}
  }
  void queryChanged(String value){
    final seq=++searchVersion;
    searchDelay?.cancel();setState(()=>found=null);
    final q=value.trim().replaceFirst(RegExp(r'^@'),'');
    if(q.length<2 || widget.contactsOnly)return;
    searchDelay=Timer(const Duration(milliseconds:500),()async{
      try{
        final local=await call('searchChats',{'query':q,'limit':50});
        if(!mounted||seq!=searchVersion)return;
        final remote=await call('searchPublicChats',{'query':q});
        final ids=<int>{...(local['chat_ids'] as List).cast<int>(),...(remote['chat_ids'] as List).cast<int>()};
        for(final id in ids){if(!mounted||seq!=searchVersion)return;if(!chats.containsKey(id))chats[id]=await call('getChat',{'chat_id':id});}
        if(mounted&&seq==searchVersion)setState(()=>found=ids.toList());
      }catch(e){if(seq==searchVersion)report(e);}
    });
  }
  void composing(String value){
    if(selected==null||value.isEmpty)return;
    final now=DateTime.now();
    if(lastTyping!=null&&now.difference(lastTyping!).inSeconds<5)return;
    lastTyping=now;
    unawaited(call('sendChatAction',{'chat_id':selected,'action':{'@type':'chatActionTyping'}}).then<void>((_){},onError:(Object _){}));
  }
  bool get configured=>TelegramAccount.apiId>0&&RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(TelegramAccount.apiHash);
  bool get ready=>stage=='authorizationStateReady';
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);if(Platform.isAndroid&&configured)WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)unawaited(start());});}
  Future<J> call(String t,[J args=const {}]) async {
    final c=client;
    if(c==null)throw StateError('Telegram не подключён');
    return c.call(t,args);
  }
  void report(Object e){if(mounted)setState(()=>error=e is TelegramError?e.toString():'Не удалось выполнить операцию Telegram. Проверьте соединение и повторите.');}
  Future<void> start() async {
    if(!configured||starting||client!=null)return;
    setState((){starting=true;error='';});
    try{
      final pending=_closing[widget.uid];
      if(pending!=null)await pending.timeout(const Duration(seconds:30));
      if(!mounted)return;
      final dir=await getApplicationSupportDirectory();
      final scope=base64Url.encode(utf8.encode(widget.uid));
      final path=Directory('${dir.path}/telegram/$scope');
      await path.create(recursive:true);
      final k='nexchat.telegram.db.v1.$scope';
      var secret=await store.read(key:k);
      if(secret==null){
        final rng=Random.secure();
        secret=base64Encode(List<int>.generate(32,(_)=>rng.nextInt(256)));
        await store.write(key:k,value:secret);
      }
      if(!mounted)return;
      directory=path.path;key=secret;
      final c=TelegramNative.instance.open();
      client=c;
      subscription=c.updates.listen(update);
      await call('setLogVerbosityLevel',{'new_verbosity_level':0});
      await call('getOption',{'name':'version'});
    }catch(e){
      final c=client;
      if(c!=null){await subscription?.cancel();c.close();_closing[widget.uid]=c.closed.future;client=null;}
      report(e);
    }
    finally{if(mounted)setState(()=>starting=false);}
  }
  void update(J data){
    if(!mounted)return;
    switch(data['@type']){
      case 'updateAuthorizationState':
        final state=obj(data['authorization_state']);
        if(state==null)return;
        final next=kind(state);
        if(next==stage&&next!='authorizationStateWaitOtherDeviceConfirmation')return;
        setState((){stage=next;input.clear();error='';qr=state['link']?.toString();});
        if(next=='authorizationStateWaitTdlibParameters')unawaited(parameters());
        if(next=='authorizationStateReady'){unawaited(loadChats());unawaited(directorySync());unawaited(networkPolicy());}
        if(next=='authorizationStateLoggingOut'||next=='authorizationStateClosing'){
          setState((){selected=null;chats.clear();order.clear();messages.clear();});
        }
        break;
      case 'updateConnectionState':
        setState(()=>connection=switch(kind(data['state'])){
          'connectionStateReady'=>'В сети','connectionStateConnecting'=>'Подключение…','connectionStateUpdating'=>'Синхронизация…','connectionStateWaitingForNetwork'=>'Нет сети',_=>'Соединение…'});
        break;
      case 'updateChatActiveStories':
        final story=obj(data['active_stories']);
        if(story!=null&&story['chat_id'] is int)setState(()=>activeStories[story['chat_id'] as int]=story);
        break;
      case 'updateChatPosition':
        final chat=chats[data['chat_id']],position=obj(data['position']);
        if(chat!=null&&position!=null)setState((){
          final positions=(chat['positions'] as List? ?? []).map(obj).whereType<J>().toList();
          positions.removeWhere((p)=>kind(p['list'])==kind(position['list']));
          positions.add(position);
          chat['positions']=positions;sortChats();
        });
        break;
      case 'updateNewChat':
        final chat=obj(data['chat']);
        if(chat!=null&&chat['id'] is int)setState((){chats[chat['id'] as int]=chat;sortChats();});
        break;
      case 'updateUser':
        final user=obj(data['user']);if(user!=null){users[user['id']]=user;
          if(user['is_contact']==true){contactIds.add(user['id']);}else{contactIds.remove(user['id']);}
          if(widget.contactsOnly)setState((){});}
        break;
      case 'updateSupergroup':
        final g=obj(data['supergroup']);if(g!=null){groups[g['id']]=g;if(selected!=null)setState((){});}break;
      case 'updateChatAction':
        if(data['chat_id']==selected && data['topic_id']==null){
          typingExpiry?.cancel();setState(()=>typing=kind(data['action'])=='chatActionTyping'?'печатает…':null);
          typingExpiry=Timer(const Duration(seconds:6),(){if(mounted)setState(()=>typing=null);});
        }break;
      case 'updateChatReadOutbox':
      case 'updateChatHasProtectedContent':
      case 'updateChatTitle':
      case 'updateChatLastMessage':
      case 'updateChatReadInbox':
        final chat=chats[data['chat_id']];
        if(chat!=null)setState((){
          for(final k in ['last_read_outbox_message_id','has_protected_content']){if(data.containsKey(k))chat[k]=data[k];}
          if(data.containsKey('title'))chat['title']=data['title'];
          if(data.containsKey('last_message'))chat['last_message']=data['last_message'];
          if(data.containsKey('unread_count'))chat['unread_count']=data['unread_count'];
          if(data.containsKey('positions')){chat['positions']=data['positions'];sortChats();}
        });
        break;
      case 'updateNewMessage':
      case 'updateMessageSendFailed':
      case 'updateMessageSendSucceeded':
        final m=obj(data['message']);
        if(m!=null&&m['chat_id']==selected&&m['id'] is int){
          setState((){messages.remove(data['old_message_id']);messages[m['id'] as int]=m;});
          if(foreground&&m['is_outgoing']!=true)unawaited(markRead([m['id'] as int]));
        }
        break;
      case 'updateMessageContent':
        final m=messages[data['message_id']];
        if(data['chat_id']==selected&&m!=null)setState(()=>m['content']=data['new_content']);
        break;
      case 'updateDeleteMessages':
        if(data['chat_id']==selected)setState((){
          for(final id in (data['message_ids'] as List? ?? [])){messages.remove(id);}
        });
        break;
    }
  }
  Future<void> parameters() async {
    try{
      await call('setTdlibParameters',{
        'use_test_dc':false,'database_directory':directory,'files_directory':'$directory/files',
        'database_encryption_key':key,'use_file_database':true,'use_chat_info_database':true,
        'use_message_database':true,'use_secret_chats':false,'api_id':TelegramAccount.apiId,
        'api_hash':TelegramAccount.apiHash,'system_language_code':'ru','device_model':'NEXCHAT Android',
        'system_version':Platform.operatingSystemVersion,'application_version':'2.0 experimental'
      });
    }catch(e){report(e);}
  }
  Future<void> authenticate() async {
    if(busy)return;
    final value=stage=='authorizationStateWaitPassword'?input.text:input.text.trim();
    if(value.isEmpty)return;
    setState((){busy=true;error='';});
    try{
      switch(stage){
        case 'authorizationStateWaitPhoneNumber':await call('setAuthenticationPhoneNumber',{'phone_number':value});break;
        case 'authorizationStateWaitCode':await call('checkAuthenticationCode',{'code':value});break;
        case 'authorizationStateWaitPassword':await call('checkAuthenticationPassword',{'password':value});break;
        case 'authorizationStateWaitEmailAddress':await call('setAuthenticationEmailAddress',{'email_address':value});break;
        case 'authorizationStateWaitEmailCode':await call('checkAuthenticationEmailCode',{'code':{'@type':'emailAddressAuthenticationCode','code':value}});break;
      }
      input.clear();
    }catch(e){report(e);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  BigInt chatOrder(int id){
    final p=(chats[id]?['positions'] as List? ?? []).map(obj).whereType<J>().where((v)=>kind(v['list'])==listType);
    return p.isEmpty?BigInt.zero:BigInt.tryParse(p.first['order'].toString())??BigInt.zero;
  }
  void sortChats(){
    final ids=chats.keys.where((id)=>chatOrder(id)>BigInt.zero).toList()..sort((a,b)=>chatOrder(b).compareTo(chatOrder(a)));
    order..clear()..addAll(ids);
  }
  Future<void> loadChats({bool more=false}) async {
    if(loadingChats||!ready)return;
    setState(()=>loadingChats=true);
    try{
      final list={'@type':listType};
      try{await call('loadChats',{'chat_list':list,'limit':50});}
      on TelegramError catch(e){if(e.code!=404)rethrow;}
      final data=await call('getChats',{'chat_list':list,'limit':more?order.length+50:max(50,order.length)});
      final ids=(data['chat_ids'] as List? ?? []).whereType<int>().toList();
      for(final id in ids){if(!chats.containsKey(id)){chats[id]=await call('getChat',{'chat_id':id});}}
      if(mounted)setState((){sortChats();if(order.isEmpty)order.addAll(ids);});
    }catch(e){report(e);}
    finally{if(mounted)setState(()=>loadingChats=false);}
  }
  Future<void> open(int id) async {
    final previous=selected;
    if(previous!=null)await closeChat();
    if(!mounted)return;
    setState((){selected=id;typing=null;lastTyping=null;messages.clear();error='';});
    try{await call('openChat',{'chat_id':id});if(selected!=id)return;await history();}catch(e){report(e);}
  }
  Future<void> closeChat() async {
    final id=selected;
    historyVersion++;
    if(mounted)setState((){selected=null;messages.clear();loadingHistory=false;composer.clear();});
    if(id!=null){try{await call('closeChat',{'chat_id':id});}catch(_){}}
    unawaited(loadChats());
  }
  Future<void> markRead(List<int> ids) async {
    final id=selected;
    if(id==null||ids.isEmpty||!foreground)return;
    try{await call('viewMessages',{'chat_id':id,'message_ids':ids,'source':{'@type':'messageSourceChatHistory'},'force_read':false});}catch(_){}
  }
  Future<void> history({bool more=false}) async {
    final id=selected;
    if(id==null||loadingHistory)return;
    final version=++historyVersion;
    setState(()=>loadingHistory=true);
    try{
      final oldest=messages.keys.isEmpty?0:messages.keys.reduce(min);
      final result=await call('getChatHistory',{'chat_id':id,'from_message_id':more?oldest:0,'offset':0,'limit':50,'only_local':false});
      if(!mounted||selected!=id||version!=historyVersion)return;
      final fetched=(result['messages'] as List? ?? []).map(obj).whereType<J>().toList();
      setState((){for(final m in fetched){if(m['id'] is int)messages[m['id'] as int]=m;}});
      await markRead(fetched.where((m)=>m['is_outgoing']!=true).map((m)=>m['id']).whereType<int>().toList());
    }catch(e){report(e);}
    finally{if(mounted&&version==historyVersion)setState(()=>loadingHistory=false);}
  }
  Future<void> dictate() async {
    final id=selected,original=composer.value;
    if(id==null||busy)return;
    final words=await openDictation(context);
    if(!mounted||id!=selected||words==null||busy||composer.text!=original.text)return;
    final next=insertDictation(original,words);
    if(next.text.length>4096){report(const TelegramError(400,'Результат превышает 4096 символов.'));return;}
    composer.value=next;
  }
  Future<void> editWithAi() async {
    final original=composer.text;
    if(original.isEmpty||busy)return;
    final revised=neutralizeLocal(original);
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(scrollable:true,title:const Text('Локальный редактор'),content:SelectableText(revised),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Применить'))]));
    if(mounted&&ok==true&&composer.text==original)composer.text=revised;
  }
  Future<void> sendText() async {
    final id=selected,value=composer.text.trim();
    if(id==null||value.isEmpty||busy)return;
    setState(()=>busy=true);
    try{
      final m=await call('sendMessage',{'chat_id':id,'input_message_content':{
        '@type':'inputMessageText','text':textContent(value),'clear_draft':true}});
      if(mounted&&selected==id)setState((){if(m['id'] is int)messages[m['id'] as int]=m;composer.clear();});
    }catch(e){report(e);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> attachment() async {
    final id=selected;
    if(id==null||busy)return;
    setState(()=>busy=true);
    try{
      final picked=await FilePicker.platform.pickFiles();
      final file=picked?.files.single;
      final path=file?.path;
      if(path==null||selected!=id||!mounted)return;
      final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
        title:const Text('Отправить файл в Telegram?'),
        content:Text(file!.name),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Отправить'))]));
      if(confirmed!=true||!mounted||selected!=id)return;
      final local={'@type':'inputFileLocal','path':path};
      final ext=(file!.extension??'').toLowerCase();
      final J content;
      if(['jpg','jpeg','png'].contains(ext)){
        content={'@type':'inputMessagePhoto','photo':{'@type':'inputPhoto','photo':local,'added_sticker_file_ids':[],'width':0,'height':0},'caption':textContent('')};
      }else if(ext=='mp4'){
        content={'@type':'inputMessageVideo','video':{'@type':'inputVideo','video':local,'added_sticker_file_ids':[],'duration':0,'width':0,'height':0,'supports_streaming':true},'caption':textContent('')};
      }else{
        content={'@type':'inputMessageDocument','document':{'@type':'inputDocument','document':local,'disable_content_type_detection':false},'caption':textContent('')};
      }
      final m=await call('sendMessage',{'chat_id':id,'input_message_content':content});
      if(mounted&&selected==id&&m['id'] is int)setState(()=>messages[m['id'] as int]=m);
    }catch(e){report(e);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  String preview(J? m){
    final c=obj(m?['content']);
    if(c==null)return '';
    if(c['is_secret']==true||m?['self_destruct_type']!=null)return 'Самоуничтожающееся сообщение — откройте в официальном клиенте';
    final value=formatted(c['text']??c['caption']);
    if(value.isNotEmpty)return value;
    return switch(kind(c)){
      'messagePhoto'=>'Фото','messageVideo'=>'Видео','messageDocument'=>obj(c['document'])?['file_name']?.toString()??'Файл',
      'messageVoiceNote'=>'Голосовое сообщение','messageSticker'=>'Стикер','messageAnimation'=>'Анимация',
      _=>'Сообщение Telegram (формат пока не поддерживается)'};
  }
  List<NexLink> messageLinks(J? m){
    final c=obj(m?['content']);
    if(c==null||c['is_secret']==true||m?['self_destruct_type']!=null||m?['ephemeral_content']!=null)return [];
    final t=obj(c['text']??c['caption']), value=formatted(t);
    final links=<NexLink>[];
    for(final raw in t?['entities'] as List? ?? []){
      final e=obj(raw), type=obj(e?['type']);
      final offset=e?['offset'],len=e?['length'];
      if(offset is! int||len is! int||offset<0||len<1||offset+len>value.length)continue;
      final dest = switch (kind(type)) {
        'textEntityTypeTextUrl' => type?['url']?.toString(),
        'textEntityTypeUrl' => value.substring(offset, offset + len),
        _ => null,
      };
      if (dest != null) {
        final uri = nexWebUri(dest.contains(':') ? dest : 'https://$dest');
        if (uri != null) links.add(NexLink(offset,offset+len,uri));
      }
    }
    return links;
  }
  J? photoFile(J? p){
    final sizes=(p?['sizes'] as List? ?? []).map(obj).whereType<J>().toList();
    sizes.sort((a,b)=>((b['width'] as int? ?? 0)*(b['height'] as int? ?? 0)).compareTo((a['width'] as int? ?? 0)*(a['height'] as int? ?? 0)));
    return sizes.isEmpty?null:obj(sizes.first['photo']);
  }
  J? mediaFile(J? content){
    return switch(kind(content)){
      'messagePhoto'||'storyContentPhoto'=>photoFile(obj(content?['photo'])),
      'messageVideo'||'storyContentVideo'=>obj(obj(content?['video'])?['video']),
      'messageDocument'=>obj(obj(content?['document'])?['document']),
      'messageVoiceNote'=>obj(obj(content?['voice_note'])?['voice']),
      _=>null};
  }
  bool protected(J? m)=>m==null||m['self_destruct_type']!=null||m['ephemeral_content']!=null||obj(m['content'])?['is_secret']==true||m['can_be_saved']==false;
  Future<void> showMedia(J content,{String title='Telegram',bool allowDownload=true}) async {
    if(!allowDownload)return;
    final media=mediaFile(content);
    if(media==null||media['id'] is! int)return;
    final mediaType=kind(content);
    if(content['has_spoiler']==true){
      final show=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Скрытое медиа'),content:const Text('Показать содержимое?'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Показать'))]));
      if(show!=true||!mounted)return;
    }
    if(media['size'] is int&&media['size']>50*1024*1024){report(const TelegramError(400,'Файл больше 50 МБ.'));return;}
    if(!mounted||busy)return;
    setState((){busy=true;error='';});
    try{
      final result=await call('downloadFile',{'file_id':media['id'],'priority':16,'offset':0,'limit':0,'synchronous':true});
      final local=obj(result['local']),path=local?['path']?.toString()??'';
      if(local?['is_downloading_completed']!=true||path.isEmpty||!await File(path).exists())throw StateError('Incomplete file');
      if(!mounted)return;
      if(mediaType=='messageVoiceNote'){
        await Navigator.push(context,MaterialPageRoute(builder:(_)=>_TelegramVoice(path)));
      }else if(mediaType=='messageDocument'){
        final name=(obj(content['document'])?['file_name']??'document').toString().split(RegExp(r'[/\\]')).last;
        if(await File(path).length()>50*1024*1024)throw StateError('File too large');
        await FilePicker.platform.saveFile(fileName:name,bytes:await File(path).readAsBytes());
      }else{
        await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>_TelegramMedia(title:title,path:path,video:mediaType=='messageVideo'||mediaType=='storyContentVideo')));
      }
    }catch(e){report(e);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> stories(int id) async {
    if(busy)return;
    try{
      final list=await call('getChatActiveStories',{'chat_id':id});
      final infos=(list['stories'] as List? ?? []).map(obj).whereType<J>().toList();
      if(!mounted)return;
      final chosen=await showDialog<int>(context:context,builder:(c)=>SimpleDialog(title:const Text('Истории Telegram'),children:[
        if(infos.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Нет активных историй')),
        for(final info in infos)SimpleDialogOption(onPressed:()=>Navigator.pop(c,info['story_id'] as int),child:Text('История • '+DateTime.fromMillisecondsSinceEpoch((info['date'] as int? ?? 0)*1000).toLocal().toString().substring(0,16))),
      ]));
      if(chosen==null||!mounted)return;
      final story=await call('getStory',{'story_poster_chat_id':id,'story_id':chosen,'only_local':false});
      final content=obj(story['content']);
      if(content==null||!mounted)return;
      await call('openStory',{'story_poster_chat_id':id,'story_id':chosen});
      try{await showMedia(content,title:'История Telegram',allowDownload:story['can_be_forwarded']==true);}
      finally{await call('closeStory',{'story_poster_chat_id':id,'story_id':chosen});}
    }catch(e){report(e);}
  }
  Widget messageBody(J? m){
    final content=obj(m?['content']),file=mediaFile(content);
    final label=preview(m);
    return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      NexLinkText(label,account:widget.uid,links:messageLinks(m)),
      if(file!=null&&content!=null&&!protected(m)&&chats[selected]?['has_protected_content']!=true)TextButton.icon(onPressed:busy?null:()=>showMedia(content),icon:const Icon(Icons.play_circle_outline),label:Text(kind(content)=='messageDocument'?'Загрузить файл':'Открыть медиа')),
    ]);
  }
  Future<void> logoutTelegram() async {
    final confirm=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Выйти из Telegram?'),content:const Text('Сеанс Telegram на этом устройстве будет завершён. Аккаунт NEXCHAT останется.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Выйти'))]));
    if(confirm!=true||!mounted)return;
    final c=client;
    try{
      await call('logOut');
      if(c!=null)await c.closed.future.timeout(const Duration(seconds:30));
      await subscription?.cancel();
      if(mounted)setState((){client=null;stage='';selected=null;chats.clear();order.clear();messages.clear();});
    }catch(e){report(e);}
  }
  @override void dispose(){
    WidgetsBinding.instance.removeObserver(this);typingExpiry?.cancel();searchDelay?.cancel();input.dispose();composer.dispose();search.dispose();
    unawaited(subscription?.cancel()??Future<void>.value());
    final c=client;
    if(c!=null){
      final done=c.closed.future;
      final uid=widget.uid;
      _closing[uid]=done;
      unawaited(done.then((_) {if(identical(_closing[uid],done))_closing.remove(uid);}));
      c.close();
    }
    super.dispose();
  }
  Widget login(){
    final label=switch(stage){
      'authorizationStateWaitPhoneNumber'=>'Номер телефона (+998...)',
      'authorizationStateWaitCode'=>'Код Telegram',
      'authorizationStateWaitPassword'=>'Пароль двухэтапной аутентификации',
      'authorizationStateWaitEmailAddress'=>'Email для входа',
      'authorizationStateWaitEmailCode'=>'Код из письма',
      _=>null};
    return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Icon(Icons.send_rounded,size:56),const Text('Telegram • экспериментальный клиент'),
      const Text('Подключение напрямую к Telegram. NEXCHAT не получает номер, коды или переписки.'),
      if(!configured)const Text('Для этой сборки ещё не задан API ID / API Hash приложения.'),
      if(configured&&client==null)FilledButton(onPressed:starting?null:start,child:const Text('Подключить Telegram')),
      if(starting)const CircularProgressIndicator(),
      if(label!=null)...[
        TextField(controller:input,obscureText:stage=='authorizationStateWaitPassword',autocorrect:false,decoration:InputDecoration(labelText:label),onSubmitted:(_)=>authenticate()),
        FilledButton(onPressed:busy?null:authenticate,child:const Text('Продолжить')),
        if(stage=='authorizationStateWaitPhoneNumber')TextButton(onPressed:() async {try{await call('requestQrCodeAuthentication',{'other_user_ids':[]});}catch(e){report(e);}},child:const Text('Войти по QR-коду')),
      ],
      if(qr!=null&&stage=='authorizationStateWaitOtherDeviceConfirmation')...[
        const Text('Отсканируйте в официальном Telegram → Устройства → Подключить устройство'),
        Container(color:Colors.white,padding:const EdgeInsets.all(12),child:QrImageView(data:qr!,size:200)),
      ],
      if(stage=='authorizationStateWaitTdlibParameters')TextButton(onPressed:parameters,child:const Text('Повторить инициализацию')),
      if(stage=='authorizationStateWaitRegistration'||stage=='authorizationStateWaitPremiumPurchase')const Text('Завершите этот этап в официальном приложении Telegram.'),
      if(error.isNotEmpty)Text(error),
      if(stage=='authorizationStateWaitCode')const Text('Никому не сообщайте код. Вводите его только на этом устройстве.'),
    ])));
  }
  String title(int id)=>id==selfId?'Избранное':chats[id]?['title']?.toString()??'Telegram';
  String contactTitle(int id){
    final u=users[id];return [u?['first_name'],u?['last_name']].whereType<String>().where((s)=>s.isNotEmpty).join(' ');
  }
  Future<void> openContact(int uid) async{
    try{final c=await call('createPrivateChat',{'user_id':uid,'force':true});
      if(mounted){chats[c['id']]=c;await open(c['id']);}
    }catch(e){report(e);}
  }
  Future<void> join(int id)async{
    if(busy)return;setState(()=>busy=true);
    try{
      final r=await call('joinChat',{'chat_id':id});
      if(mounted)setState(()=>error=switch(kind(r)){'chatJoinResultRequestSent'=>'Заявка отправлена','chatJoinResultGuardBotApprovalRequired'=>'Для вступления требуется проверка бота в Telegram','chatJoinResultDeclined'=>'Заявка отклонена',_=>''});
    }catch(e){report(e);}finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> messageActions(J m)async{
    final id=selected,mid=m['id'];if(id==null||mid==null||busy)return;
    try{
      final p=await call('getMessageProperties',{'chat_id':id,'message_id':mid});
      if(!mounted||selected!=id)return;
      final actions=<String,String>{
        if(p['can_be_edited']==true&&kind(m['content'])=='messageText')'edit':'Редактировать',
        if(p['can_be_forwarded']==true && chats[id]?['has_protected_content']!=true)'forward':'Переслать',
        if(p['can_be_deleted_only_for_self']==true)'delete':'Удалить у себя',
        if(p['can_be_deleted_for_all_users']==true)'revoke':'Удалить для всех',
      };
      if(actions.isEmpty)return;
      final action=await showModalBottomSheet<String>(context:context,builder:(c)=>SafeArea(child:ListView(shrinkWrap:true,children:[for(final a in actions.entries)ListTile(title:Text(a.value),onTap:()=>Navigator.pop(c,a.key))])));
      if(!mounted||selected!=id||action==null)return;
      final args={'chat_id':id,'message_id':mid};
      if(action=='edit'){
        var draft=formatted(obj(m['content'])?['text']);
        final result=await showDialog<String>(context:context,builder:(c)=>AlertDialog(scrollable:true,title:const Text('Редактировать сообщение'),content:TextFormField(initialValue:draft,maxLength:4096,maxLines:null,onChanged:(s)=>draft=s),
          actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,draft.trim()),child:const Text('Сохранить'))]));
        if(result==null||result.isEmpty)return;
        await call('editMessageText',{...args,'input_message_content':{'@type':'inputMessageText','text':textContent(result)}});
      }else if(action=='forward'){
        final targets=<int>{if(selfId!=null)selfId!,...chats.keys.where((k)=>(chats[k]?['positions'] as List? ?? []).isNotEmpty)};
        final to=await showModalBottomSheet<int>(context:context,builder:(c)=>SafeArea(child:ListView.builder(itemCount:targets.length,itemBuilder:(_,i){final target=targets.elementAt(i);return ListTile(title:Text(title(target)),onTap:()=>Navigator.pop(c,target));})));
        if(to==null)return;
        final r=await call('forwardMessages',{'chat_id':to,'from_chat_id':id,'message_ids':[mid],'send_copy':false,'remove_caption':false});
        if((r['messages'] as List?)?.firstOrNull==null)throw const TelegramError(400,'Пересылка недоступна.');
      }else{
        final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text('${actions[action]}?'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))]));
        if(ok==true)await call('deleteMessages',{'chat_id':id,'message_ids':[mid],'revoke':action=='revoke'});
      }
    }catch(e){report(e);}
  }
  Widget chatList(){
    final contacts=widget.contactsOnly,q=search.text.trim().toLowerCase();
    final ids=contacts?contactIds.where((id)=>contactTitle(id).toLowerCase().contains(q)).toList()
        :found??<int>{if(!archive&&selfId!=null)selfId!,...order}.where((id)=>title(id).toLowerCase().contains(q)).toList();
    return Column(children:[
      ListTile(title:Text(contacts?'Контакты Telegram':archive?'Архив Telegram':'Telegram'),subtitle:Text(connection),trailing:PopupMenuButton<String>(onSelected:(v){if(v=='logout'){logoutTelegram();}else{search.clear();searchVersion++;searchDelay?.cancel();setState((){archive=!archive;found=null;sortChats();});loadChats();}},itemBuilder:(_)=>[
        if(!contacts)PopupMenuItem(value:'archive',child:Text(archive?'Основные чаты':'Архив')),const PopupMenuItem(value:'logout',child:Text('Выйти из Telegram'))])),
      TextField(controller:search,onChanged:queryChanged,decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:contacts?'Найти контакт':'Чаты и публичные имена Telegram')),
      if(error.isNotEmpty)Text(error),
      Expanded(child:RefreshIndicator(onRefresh:contacts?directorySync:()=>loadChats(),child:ListView.builder(physics:const AlwaysScrollableScrollPhysics(),itemCount:ids.length+(!contacts&&q.isEmpty?1:0),itemBuilder:(_,i){
        if(i==ids.length)return TextButton(onPressed:loadingChats?null:()=>loadChats(more:true),child:const Text('Загрузить ещё'));
        final id=ids[i],c=chats[id];
        return ListTile(title:Text(contacts?contactTitle(id):title(id)),subtitle:contacts?null:Text(preview(obj(c?['last_message'])),maxLines:1,overflow:TextOverflow.ellipsis),
          trailing:!contacts&&(c?['unread_count'] as int? ?? 0)>0?Text(c!['unread_count'].toString()):null,onTap:()=>contacts?openContact(id):open(id));
      }))),if(loadingChats)const LinearProgressIndicator()
    ]);
  }
  Widget chatView(){
    final id=selected;
    final group=groups[obj(chats[id]?['type'])?['supergroup_id']];
    final canJoin=kind(group?['status'])=='chatMemberStatusLeft';
    final sorted=messages.keys.toList()..sort((a,b)=>b.compareTo(a));
    return Column(children:[
      ListTile(leading:IconButton(onPressed:closeChat,icon:const Icon(Icons.arrow_back)),title:Text(title(id!)),subtitle:typing==null?null:Text(typing!),trailing:Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:'Истории',onPressed:()=>stories(id),icon:const Icon(Icons.auto_stories)),IconButton(onPressed:()=>history(),icon:const Icon(Icons.refresh))])),
      if(error.isNotEmpty)Text(error),
      if(canJoin)TextButton(onPressed:busy?null:()=>join(id),child:const Text('Присоединиться')),
      Expanded(child:ListView.builder(reverse:true,itemCount:sorted.length+1,itemBuilder:(_,i){
        if(i==sorted.length)return TextButton(onPressed:loadingHistory?null:()=>history(more:true),child:const Text('Загрузить историю'));
        final n=sorted[i],m=messages[n]!,out=m['is_outgoing']==true;
        final state=telegramDelivery(m,chats[id]?['last_read_outbox_message_id'] as int? ?? 0);
        return GestureDetector(onLongPress:()=>messageActions(m),onSecondaryTap:()=>messageActions(m),child:Align(alignment:out?Alignment.centerRight:Alignment.centerLeft,child:Container(
          constraints:const BoxConstraints(maxWidth:420),margin:const EdgeInsets.all(6),padding:const EdgeInsets.all(12),
          decoration:BoxDecoration(color:Theme.of(context).colorScheme.secondaryContainer,borderRadius:BorderRadius.circular(12)),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.end,children:[messageBody(m),if(state!=null)Text(state,style:Theme.of(context).textTheme.labelSmall)]))));
      })),
      if(loadingHistory)const LinearProgressIndicator(),
      SafeArea(top:false,child:Row(children:[
        IconButton(onPressed:busy?null:attachment,icon:const Icon(Icons.attach_file)),
        Expanded(child:Container(margin:const EdgeInsets.symmetric(vertical:6),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(24)),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[NexAiButton(onPressed:busy?null:editWithAi),Expanded(child:TextField(controller:composer,onChanged:composing,enabled:!busy,minLines:1,maxLines:5,decoration:const InputDecoration(hintText:'Сообщение',border:InputBorder.none,contentPadding:EdgeInsets.symmetric(vertical:14,horizontal:4)))),NexDictationButton(onPressed:busy?null:dictate)]))),
        Padding(padding:const EdgeInsets.symmetric(horizontal:6),child:IconButton.filled(onPressed:busy?null:sendText,icon:const Icon(Icons.send))),
      ])),
    ]);
  }
  @override Widget build(BuildContext context){
    if(!Platform.isAndroid)return const Center(child:Text('Экспериментальный Telegram-клиент доступен только на Android.'));
    return ready?selected==null?chatList():chatView():login();
  }
}

class _TelegramMedia extends StatefulWidget{
  final String title,path;
  final bool video;
  const _TelegramMedia({required this.title,required this.path,required this.video});
  @override State<_TelegramMedia> createState()=>_TelegramMediaState();
}
class _TelegramMediaState extends State<_TelegramMedia>{
  VideoPlayerController? controller;
  String? error;
  @override void initState(){super.initState();if(widget.video)load();}
  Future<void> load()async{
    try{final c=VideoPlayerController.file(File(widget.path));controller=c;await c.initialize();if(mounted)setState((){});}
    catch(_){if(mounted)setState(()=>error='Не удалось воспроизвести видео.');}
  }
  @override void dispose(){controller?.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final c=controller;
    return Scaffold(appBar:AppBar(title:Text(widget.title)),body:Center(child:error!=null?Text(error!):!widget.video?InteractiveViewer(child:Image.file(File(widget.path),errorBuilder:(_,__,___)=>const Text('Не удалось открыть фото'))):c==null||!c.value.isInitialized?const CircularProgressIndicator():Column(mainAxisSize:MainAxisSize.min,children:[
      AspectRatio(aspectRatio:c.value.aspectRatio,child:VideoPlayer(c)),VideoProgressIndicator(c,allowScrubbing:true),IconButton(onPressed:()async{if(c.value.isPlaying){await c.pause();}else{await c.play();}if(mounted)setState((){});},icon:Icon(c.value.isPlaying?Icons.pause:Icons.play_arrow))
    ])));
  }
}

String? telegramDelivery(J message,int readThrough){
  if(message['is_outgoing']!=true)return null;
  return switch(kind(message['sending_state'])){
    'messageSendingStatePending'=>'Отправляется',
    'messageSendingStateFailed'=>'Ошибка отправки',
    _=>(message['id'] as int)<=readThrough?'Прочитано':'Отправлено в Telegram'
  };
}
class _TelegramVoice extends StatefulWidget{
  final String path;
  const _TelegramVoice(this.path);
  @override State<_TelegramVoice> createState()=>_TelegramVoiceState();
}
class _TelegramVoiceState extends State<_TelegramVoice>{
  final player=AudioPlayer();
  @override void dispose(){unawaited(player.dispose());super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Голосовое сообщение')),body:Center(child:
    StreamBuilder<PlayerState>(stream:player.onPlayerStateChanged,builder:(_,s)=>IconButton(icon:Icon(s.data==PlayerState.playing?Icons.pause:Icons.play_arrow),onPressed:()async{
      try{if(player.state==PlayerState.playing){await player.pause();}else if(player.state==PlayerState.paused){await player.resume();}else{await player.play(DeviceFileSource(widget.path));}}
      catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Ошибка воспроизведения')));}
    }))));
}
