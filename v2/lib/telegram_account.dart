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
import 'profile_music.dart';
import 'package:video_player/video_player.dart';

typedef J = Map<String,dynamic>;
J? obj(dynamic value)=>value is Map?Map<String,dynamic>.from(value):null;
String kind(dynamic value)=>obj(value)?['@type']?.toString()??'';
String formatted(dynamic value)=>obj(value)?['text']?.toString()??'';
J textContent(String text)=>{'@type':'formattedText','text':text,'entities':[]};

/// Experimental, direct Telegram connection, completely separate from NEXCHAT.
class TelegramAccount extends StatefulWidget {
  final String uid;
  final ProfileApi? ai;
  const TelegramAccount({super.key,required this.uid,this.ai});
  static const apiId=int.fromEnvironment('TELEGRAM_API_ID');
  static const apiHash=String.fromEnvironment('TELEGRAM_API_HASH');
  @override State<TelegramAccount> createState()=>_TelegramAccountState();
}
class _TelegramAccountState extends State<TelegramAccount> {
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
  bool get configured=>TelegramAccount.apiId>0&&RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(TelegramAccount.apiHash);
  bool get ready=>stage=='authorizationStateReady';
  @override void initState(){super.initState();if(Platform.isAndroid&&configured)WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)unawaited(start());});}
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
        if(next=='authorizationStateReady')unawaited(loadChats());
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
      case 'updateChatTitle':
      case 'updateChatLastMessage':
      case 'updateChatReadInbox':
        final chat=chats[data['chat_id']];
        if(chat!=null)setState((){
          if(data.containsKey('title'))chat['title']=data['title'];
          if(data.containsKey('last_message'))chat['last_message']=data['last_message'];
          if(data.containsKey('unread_count'))chat['unread_count']=data['unread_count'];
          if(data.containsKey('positions')){chat['positions']=data['positions'];sortChats();}
        });
        break;
      case 'updateNewMessage':
      case 'updateMessageSendSucceeded':
        final m=obj(data['message']);
        if(m!=null&&m['chat_id']==selected&&m['id'] is int){
          setState((){messages.remove(data['old_message_id']);messages[m['id'] as int]=m;});
          if(m['is_outgoing']!=true)unawaited(markRead([m['id'] as int]));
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
    final p=(chats[id]?['positions'] as List? ?? []).map(obj).whereType<J>().where((v)=>kind(v['list'])=='chatListMain');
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
      final list={'@type':'chatListMain'};
      try{await call('loadChats',{'chat_list':list,'limit':50});}
      on TelegramError catch(e){if(e.code!=404)rethrow;}
      final data=await call('getChats',{'chat_list':list,'limit':more?min(order.length+50,500):max(50,order.length)});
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
    setState((){selected=id;messages.clear();error='';});
    try{await call('openChat',{'chat_id':id});await history();}catch(e){report(e);}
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
    if(id==null||ids.isEmpty)return;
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
    final api=widget.ai,id=selected,original=composer.text;
    if(api==null||id==null||busy)return;
    final result=await openNexAi(context,api,original);
    if(!mounted||id!=selected||result==null||composer.text!=original)return;
    if(result.length>4096){report(const TelegramError(400,'Результат превышает 4096 символов.'));return;}
    composer.text=result;composer.selection=TextSelection.collapsed(offset:result.length);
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
      if(mediaType=='messageDocument'){
        await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:const Text('Файл загружен'),content:Text(obj(content['document'])?['file_name']?.toString()??'Документ'),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Закрыть'))]));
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
      if(file!=null&&content!=null&&!protected(m))TextButton.icon(onPressed:busy?null:()=>showMedia(content),icon:const Icon(Icons.play_circle_outline),label:Text(kind(content)=='messageDocument'?'Загрузить файл':'Открыть медиа')),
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
    input.dispose();composer.dispose();search.dispose();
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
  Widget chatList()=>Column(children:[
    ListTile(title:const Text('Telegram'),subtitle:Text(connection.isEmpty?'Личные чаты, группы и каналы':connection),trailing:IconButton(tooltip:'Выйти из Telegram',onPressed:logoutTelegram,icon:const Icon(Icons.logout))),
    TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Поиск загруженных чатов')),
    if(error.isNotEmpty)Text(error),
    Expanded(child:RefreshIndicator(onRefresh:()=>loadChats(),child:ListView(children:[
      for(final id in order.where((id)=>(chats[id]?['title']??'').toString().toLowerCase().contains(search.text.toLowerCase())))
        ListTile(title:Text(chats[id]?['title']?.toString()??'Telegram'),subtitle:Text(preview(obj(chats[id]?['last_message'])),maxLines:1,overflow:TextOverflow.ellipsis),
          trailing:(chats[id]?['unread_count'] as int? ?? 0)>0?Text(chats[id]!['unread_count'].toString()):null,onTap:()=>open(id)),
      TextButton(onPressed:loadingChats?null:()=>loadChats(more:true),child:const Text('Загрузить ещё')),
    ]))),
    if(loadingChats)const LinearProgressIndicator()
  ]);
  Widget chatView(){
    final id=selected;
    final sorted=messages.keys.toList()..sort((a,b)=>b.compareTo(a));
    return Column(children:[
      ListTile(leading:IconButton(onPressed:closeChat,icon:const Icon(Icons.arrow_back)),title:Text(chats[id]?['title']?.toString()??'Telegram'),trailing:Row(mainAxisSize:MainAxisSize.min,children:[if(id!=null)IconButton(tooltip:'Истории',onPressed:()=>stories(id),icon:const Icon(Icons.auto_stories)),IconButton(onPressed:()=>history(),icon:const Icon(Icons.refresh))])),
      if(error.isNotEmpty)Text(error),
      Expanded(child:ListView(reverse:true,children:[
        for(final n in sorted)Align(alignment:messages[n]?['is_outgoing']==true?Alignment.centerRight:Alignment.centerLeft,child:Container(
          constraints:const BoxConstraints(maxWidth:420),margin:const EdgeInsets.all(6),padding:const EdgeInsets.all(12),
          decoration:BoxDecoration(color:Theme.of(context).colorScheme.secondaryContainer,borderRadius:BorderRadius.circular(12)),
          child:messageBody(messages[n]))),
        TextButton(onPressed:loadingHistory?null:()=>history(more:true),child:const Text('Загрузить историю')),
      ])),
      if(loadingHistory)const LinearProgressIndicator(),
      SafeArea(top:false,child:Row(children:[
        IconButton(onPressed:busy?null:attachment,icon:const Icon(Icons.attach_file)),
        Expanded(child:Container(margin:const EdgeInsets.symmetric(vertical:6),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(24)),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[NexAiButton(onPressed:busy||widget.ai==null?null:editWithAi),Expanded(child:TextField(controller:composer,enabled:!busy,minLines:1,maxLines:5,decoration:const InputDecoration(hintText:'Сообщение',border:InputBorder.none,contentPadding:EdgeInsets.symmetric(vertical:14,horizontal:4)))),NexDictationButton(onPressed:busy?null:dictate)]))),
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
