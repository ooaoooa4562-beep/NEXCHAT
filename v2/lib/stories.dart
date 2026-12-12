import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import 'attachments.dart';
import 'profile_music.dart';
import 'social_extras.dart';
import 'profile_tools.dart';
import 'nex_live.dart';
import 'package:image/image.dart' as img;

class StoriesApi {
 final ProfileApi api;
 const StoriesApi(this.api);
 Future<List<Map<String,dynamic>>> feed({String? owner,String mode='active'}) async {
  final r=await http.get(api.uri('/stories',{'mode':mode,if(owner!=null)'owner':owner}),headers:api.headers).timeout(const Duration(seconds:20));
  if(r.statusCode!=200)throw StateError('Истории недоступны');
  return (jsonDecode(r.body) as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList();
 }
 Future<void> publish(String kind,String audience,String caption,List<int> bytes) async {
  final r=await http.post(api.uri('/stories',{'kind':kind,'audience':audience}),headers:{'Authorization':'Bearer ${api.token}','Content-Type':'application/octet-stream','X-Story-Caption':base64Encode(utf8.encode(caption))},body:bytes).timeout(const Duration(seconds:90));
  if(r.statusCode!=201)throw StateError('Не удалось опубликовать: ${r.statusCode}');
 }
 Future<Uint8List> media(String id) async {
  final client=HttpClient()..connectionTimeout=const Duration(seconds:15);
  try{
   final req=await client.getUrl(api.uri('/stories/$id/media'));
   req.followRedirects=false;req.headers.set('Authorization','Bearer ${api.token}');
   final r=await req.close().timeout(const Duration(seconds:30));
   if(r.statusCode!=200)throw StateError('История недоступна');
   return await boundedRead(r,maxAttachmentBytes).timeout(const Duration(seconds:45));
  }finally{client.close(force:true);}
 }
 Future<dynamic> action(String id,String suffix,{String method='POST',Map<String,dynamic>? body})=>api.request('/stories/$id$suffix',method:method,body:body);
}

class StoryComposer extends StatefulWidget {
 final StoriesApi api;
 const StoryComposer({super.key,required this.api});
 @override State<StoryComposer> createState()=>_StoryComposerState();
}
class _StoryComposerState extends State<StoryComposer>{
 final caption=TextEditingController();
 String kind='text',audience='self';
 Uint8List? bytes;
 bool busy=false;
 String? error;
 @override void dispose(){caption.dispose();super.dispose();}
 Future<void> pick(bool video)async{
  if(busy)return;
  setState(()=>busy=true);
  try{
   XFile? file;
   if(!video&&Platform.isAndroid){file=await ImagePicker().pickImage(source:ImageSource.gallery,maxWidth:1600,maxHeight:1600,imageQuality:85);}
   else{
    final p=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:video?['mp4']:['jpg','jpeg','png','webp'],withData:false);
    if(p!=null)file=p.xFiles.single;
   }
   if(file==null)return;
   if(await file.length()>maxAttachmentBytes)throw StateError('Лимит 8 МиБ');
   final b=await boundedRead(file.openRead(),maxAttachmentBytes);
   if(mounted)setState((){kind=video?'video':'photo';bytes=b;error=null;});
  }catch(_){if(mounted)setState(()=>error='Не удалось открыть файл. Максимум 8 МиБ.');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> filter(String effect)async{
  if(busy||kind!='photo'||bytes==null)return;
  setState(()=>busy=true);
  try{
   final source=img.decodeImage(bytes!);
   if(source==null||source.width*source.height>12000000)throw StateError('Image too large');
   final result=effect=='gray'?img.grayscale(source):img.adjustColor(source,saturation:1.35,contrast:1.15);
   final encoded=img.encodeJpg(result,quality:85);
   if(encoded.length>maxAttachmentBytes)throw StateError('Image too large');
   if(mounted)setState(()=>bytes=Uint8List.fromList(encoded));
  }catch(_){if(mounted)setState(()=>error='Не удалось применить фильтр');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> publish()async{
  if(busy||(kind=='text'&&caption.text.trim().isEmpty))return;
  setState(()=>busy=true);
  try{await widget.api.publish(kind,audience,caption.text.trim(),bytes??[]);if(mounted)Navigator.pop(context,true);}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>PopScope(canPop:!busy,child:Scaffold(appBar:AppBar(title:const Text('Новая история')),body:ListView(padding:const EdgeInsets.all(20),children:[
  if(kind=='photo'&&bytes!=null)Image.memory(bytes!,height:240,fit:BoxFit.contain,errorBuilder:(_,e,s)=>const Text('Фото не открывается')),
  if(kind=='photo'&&bytes!=null)Wrap(spacing:8,children:[ActionChip(label:const Text('Ч/Б'),onPressed:busy?null:()=>filter('gray')),ActionChip(label:const Text('Насыщенность'),onPressed:busy?null:()=>filter('color'))]),
  if(kind=='video')const ListTile(leading:Icon(Icons.movie),title:Text('MP4 выбрано')),
  Wrap(spacing:8,children:[ChoiceChip(label:const Text('Текст'),selected:kind=='text',onSelected:busy?null:(_)=>setState((){kind='text';bytes=null;})),ActionChip(label:const Text('Фото'),onPressed:busy?null:()=>pick(false)),ActionChip(label:const Text('Видео'),onPressed:busy?null:()=>pick(true))]),
  TextField(controller:caption,maxLength:500,maxLines:5,decoration:const InputDecoration(labelText:'Текст или подпись')),
  const Text('Кто увидит историю?'),
  DropdownButton<String>(value:audience,isExpanded:true,items:const [DropdownMenuItem(value:'self',child:Text('Только я')),DropdownMenuItem(value:'chats',child:Text('Участники моих чатов')),DropdownMenuItem(value:'close',child:Text('Близкие друзья'))],onChanged:busy?null:(v)=>setState(()=>audience=v!)),
  if(audience=='close')TextButton(onPressed:busy?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CloseFriendsScreen(api:widget.api.api))),child:const Text('Выбрать близких друзей')),
  const Text('История доступна 24 часа. Это публикация, а не E2EE-сообщение. Зрители могут сохранить копию.'),
  if(error!=null)Text(error!),if(busy)const LinearProgressIndicator(),
  FilledButton(onPressed:busy?null:publish,child:const Text('Опубликовать'))
 ])));
}

class StoryStrip extends StatefulWidget {
 final StoriesApi api;
 final String? owner;
 final bool composer;
 final bool saver;
 final String mode;
 final Future<void> Function(Map<String,dynamic>)? reply;
 const StoryStrip({super.key,required this.api,this.owner,this.composer=true,this.mode='active',this.reply,this.saver=false});
 @override State<StoryStrip> createState()=>_StoryStripState();
}
class _StoryStripState extends State<StoryStrip> with WidgetsBindingObserver{
 List<Map<String,dynamic>> stories=[];
 Timer? timer;
 bool loading=false;
 String? error;
 bool active=true;
 void schedule(){
   timer?.cancel();timer=null;
   if(active&&widget.mode=='active')timer=Timer.periodic(Duration(seconds:widget.saver?90:45),(_){
     if(mounted&&(ModalRoute.of(context)?.isCurrent??true))unawaited(load());
   });
 }
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);active=WidgetsBinding.instance.lifecycleState==null||WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;if(active)unawaited(load());schedule();}
 @override void didUpdateWidget(covariant StoryStrip oldWidget){super.didUpdateWidget(oldWidget);if(oldWidget.saver!=widget.saver||oldWidget.mode!=widget.mode)schedule();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.inactive)return;final next=state==AppLifecycleState.resumed;if(next==active)return;active=next;schedule();if(active&&(ModalRoute.of(context)?.isCurrent??true))unawaited(load());}
 @override void dispose(){WidgetsBinding.instance.removeObserver(this);timer?.cancel();super.dispose();}
 Future<void> load()async{
  if(loading||!active)return;loading=true;
  try{final rows=await widget.api.feed(owner:widget.owner,mode:widget.mode);if(mounted)setState((){stories=rows;error=null;});}
  catch(_){if(mounted)setState(()=>error='Истории недоступны');}
  finally{loading=false;}
 }
 Future<void> compose()async{await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>StoryComposer(api:widget.api)));if(mounted)await load();}
 Future<void> view(List<Map<String,dynamic>> rows)async{
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>StoryViewer(api:widget.api,stories:rows.reversed.toList(),reply:widget.reply)));
  if(mounted)await load();
 }
 @override Widget build(BuildContext context){
  final grouped=<String,List<Map<String,dynamic>>>{};
  for(final s in stories){final expiry=DateTime.tryParse(s['expires_at'].toString());if(widget.mode=='active'&&(expiry==null||!expiry.isAfter(DateTime.now())))continue;grouped.putIfAbsent(s['user_id'].toString(),()=>[]).add(s);}
  return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   if(error!=null)TextButton(onPressed:load,child:Text(error!)),
   SizedBox(height:96+MediaQuery.textScalerOf(context).scale(12),child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.all(8),children:[
    if(widget.composer)tile('Моя история',Icons.add,true,compose),
    if(widget.composer&&widget.owner==null)tile('Эфиры',Icons.sensors,true,()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>NexLive(api:widget.api.api)))),
    for(final g in grouped.values)tile(g.first['own']==true?'Мои истории':'@'+g.first['username'].toString(),Icons.person,g.any((s)=>s['seen']!=true),()=>view(g)),
    if(!widget.composer&&grouped.isEmpty)const Center(child:Text('Нет активных историй'))
   ]))
  ]);
 }
 Widget tile(String title,IconData icon,bool fresh,VoidCallback action)=>InkWell(onTap:action,child:SizedBox(width:84,child:Column(children:[
  Container(padding:const EdgeInsets.all(2),decoration:BoxDecoration(shape:BoxShape.circle,
    gradient:fresh?const LinearGradient(colors:[Color(0xff00ba9d),Color(0xff3974ce)]):null,
    color:fresh?null:Theme.of(context).colorScheme.outlineVariant),
    child:CircleAvatar(radius:28,backgroundColor:Theme.of(context).colorScheme.surface,child:CircleAvatar(radius:25,
      child:icon==Icons.person&&title.length>1?Text(title.characters.skip(1).first.toUpperCase()):Icon(icon)))),
  const SizedBox(height:5),Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12))
 ])));
}

class StoryViewer extends StatefulWidget {
 final StoriesApi api;
 final List<Map<String,dynamic>> stories;
 final Future<void> Function(Map<String,dynamic>)? reply;
 const StoryViewer({super.key,required this.api,required this.stories,this.reply});
 @override State<StoryViewer> createState()=>_StoryViewerState();
}
class _StoryViewerState extends State<StoryViewer> with WidgetsBindingObserver{
 int index=0,generation=0;
 Uint8List? bytes;
 VideoPlayerController? video;
 Directory? temp;
 Timer? timer;
 bool busy=true,paused=false;
 String? error,reaction;
 Map<String,dynamic> get story=>widget.stories[index];
 String get id=>story['id'].toString();
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);load();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){if(state!=AppLifecycleState.resumed){timer?.cancel();unawaited(video?.pause()??Future<void>.value());if(mounted)setState(()=>paused=true);}}
 Future<void> cleanup()async{
  timer?.cancel();final v=video;video=null;final d=temp;temp=null;
  try{await v?.dispose();}catch(_){}try{await d?.delete(recursive:true);}catch(_){}
 }
 Future<void> load()async{
  final g=++generation;
  setState((){busy=true;error=null;bytes=null;paused=false;reaction=story['reaction'] as String?;});
  await cleanup();
  try{
   final expires=DateTime.parse(story['expires_at'].toString());
   if(!expires.isAfter(DateTime.now())&&story['featured']!=true&&!(story['own']==true&&story['archived']==true))throw StateError('История истекла');
   if(story['kind']!='text'){
    final b=await widget.api.media(id);
    if(!mounted||g!=generation)return;
    bytes=b;
    if(story['kind']=='video'&&Platform.isAndroid){
     final folder=await Directory.systemTemp.createTemp('nexchat-story-');
     if(!mounted||g!=generation){await folder.delete(recursive:true);return;}
     temp=folder;
     final file=File('${folder.path}/story.mp4');await file.writeAsBytes(b);
     if(!mounted||g!=generation)return;
     final v=VideoPlayerController.file(file);video=v;await v.initialize();
     if(!mounted||g!=generation)return;
     await v.play();
     v.addListener((){if(mounted&&g==generation&&!busy&&!paused&&v.value.isCompleted){move(1);}});
    }
   }
   if(!mounted||g!=generation)return;
   if(story['kind']!='video'||Platform.isAndroid)await widget.api.action(id,'/view');
   if(!mounted||g!=generation)return;
   setState(()=>busy=false);
   if(story['kind']!='video')schedule();
  }catch(_){if(mounted&&g==generation)setState((){busy=false;error='История больше недоступна или не открывается';bytes=null;});}
 }
 void schedule(){timer?.cancel();if(!paused)timer=Timer(const Duration(seconds:7),()=>move(1));}
 void move(int delta){if(busy)return;final n=index+delta;if(n<0)return;if(n>=widget.stories.length){Navigator.pop(context);return;}setState(()=>index=n);unawaited(load());}
 Future<void> pause()async{
  setState(()=>paused=!paused);
  if(video!=null){if(paused){await video!.pause();}else{await video!.play();}}
  else if(paused){timer?.cancel();}else if(story['kind']!='video'){schedule();}
 }
 Future<void> react(String emoji)async{
  timer?.cancel();try{final next=reaction==emoji?null:emoji;await widget.api.action(id,'/reaction',method:'PUT',body:{'reaction':next});if(mounted)setState(()=>reaction=next);}
  catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Реакция не отправлена')));}
  finally{if(mounted&&!paused&&story['kind']!='video')schedule();}
 }
 Future<void> polls()async{
  timer?.cancel();if(video!=null)await video!.pause();if(!mounted)return;setState(()=>paused=true);
  await showModalBottomSheet(context:context,isScrollControlled:true,builder:(_)=>StoryPollPanel(api:widget.api.api,id:id,own:story['own']==true));
 }
 Future<void> viewers()async{
  timer?.cancel();
  try{final d=await widget.api.action(id,'/views',method:'GET') as Map;if(!mounted)return;await showModalBottomSheet(context:context,builder:(_)=>SafeArea(child:ListView(children:[ListTile(title:Text('Просмотров: ${d['count']}')),for(final v in d['viewers'] as List)ListTile(title:Text('@${v['username']}'),trailing:Text(v['reaction']?.toString()??''))])));}
  catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Список недоступен')));}
  finally{if(mounted&&!paused&&story['kind']!='video')schedule();}
 }
 Future<void> questions()async{
  timer?.cancel();if(video!=null)await video!.pause();if(!mounted)return;setState(()=>paused=true);
  await showModalBottomSheet(context:context,isScrollControlled:true,builder:(_)=>StoryQuestions(api:widget.api.api,id:id,own:story['own']==true));
 }
 Future<void> retention(String action)async{
  final archived=action=='archive'?story['archived']!=true:story['archived']==true;
  final featured=action=='feature'?story['featured']!=true:story['featured']==true;
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Сохранение истории'),content:Text(featured?'Закреплённая история останется в профиле для выбранной аудитории после 24 часов.':'Архив доступен только вам, кроме историй, закреплённых в профиле. Если оба параметра отключены, истёкшая история будет удалена.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Подтвердить'))]));
  if(yes!=true||!mounted)return;
  try{await widget.api.action(id,'/retention',method:'PUT',body:{'archived':archived,'featured':featured});if(mounted)Navigator.pop(context);}
  catch(_){if(mounted)setState(()=>error='Не удалось изменить сохранение');}
 }
 Future<void> menu(String action)async{
  timer?.cancel();if(video!=null)await video!.pause();
  if(!mounted)return;
  if(action=='archive'||action=='feature'){await retention(action);}
  else if(action=='delete'){
   final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Удалить историю?'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))]));
   if(yes==true&&mounted){try{await widget.api.action(id,'',method:'DELETE');if(mounted)Navigator.pop(context);return;}catch(_){if(mounted)setState(()=>error='Удаление не удалось');}}
  }else if(action=='report'){
   final reason=await showDialog<String>(context:context,builder:(c)=>SimpleDialog(title:const Text('Пожаловаться'),children:[for(final e in const {'spam':'Спам','harassment':'Оскорбления или угрозы','other':'Другое'}.entries)SimpleDialogOption(onPressed:()=>Navigator.pop(c,e.key),child:Text(e.value))]));
   if(reason!=null&&mounted){try{await widget.api.action(id,'/report',body:{'reason':reason});if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Жалоба отправлена')));}catch(_){if(mounted)setState(()=>error='Жалоба не отправлена');}}
  }
  if(mounted)setState(()=>paused=true);
 }
 @override void dispose(){generation++;WidgetsBinding.instance.removeObserver(this);unawaited(cleanup());super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(backgroundColor:Colors.black,appBar:AppBar(backgroundColor:Colors.black,foregroundColor:Colors.white,title:Text('@${story['username']}'),actions:[if(!busy&&error==null)IconButton(onPressed:pause,icon:Icon(paused?Icons.play_arrow:Icons.pause)),PopupMenuButton<String>(enabled:!busy,onSelected:menu,itemBuilder:(_)=>[if(story['own']==true)...[const PopupMenuItem(value:'delete',child:Text('Удалить')),PopupMenuItem(value:'archive',child:Text(story['archived']==true?'Убрать из архива':'Сохранить в архив')),PopupMenuItem(value:'feature',child:Text(story['featured']==true?'Открепить от профиля':'Закрепить в профиле'))]else const PopupMenuItem(value:'report',child:Text('Пожаловаться'))])]),body:SafeArea(child:Column(children:[
 Row(children:[for(var i=0;i<widget.stories.length;i++)Expanded(child:Container(height:3,margin:const EdgeInsets.all(2),color:i<=index?Colors.white:Colors.white30))]),
 Expanded(child:Stack(children:[
 Positioned.fill(child:Center(child:busy?const CircularProgressIndicator():error!=null?Text(error!,style:const TextStyle(color:Colors.white)):story['kind']=='photo'&&bytes!=null?Image.memory(bytes!,fit:BoxFit.contain):video!=null&&video!.value.isInitialized?AspectRatio(aspectRatio:video!.value.aspectRatio,child:VideoPlayer(video!)):story['kind']=='video'?const Text('Просмотр видео доступен на Android',style:TextStyle(color:Colors.white)):Padding(padding:const EdgeInsets.all(24),child:Text(story['caption'].toString(),textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:28))))),
 Positioned(left:0,top:0,bottom:0,width:48,child:GestureDetector(behavior:HitTestBehavior.translucent,onTap:()=>move(-1))),
 Positioned(right:0,top:0,bottom:0,width:48,child:GestureDetector(behavior:HitTestBehavior.translucent,onTap:()=>move(1)))
 ])),
 if(!busy&&error==null&&story['kind']!='text')Padding(padding:const EdgeInsets.all(12),child:Text(story['caption'].toString(),style:const TextStyle(color:Colors.white))),
 if(!busy&&error==null)Wrap(children:[TextButton.icon(onPressed:polls,icon:const Icon(Icons.poll_outlined),label:const Text('Опрос')),TextButton.icon(onPressed:questions,icon:const Icon(Icons.question_answer_outlined),label:const Text('Вопрос')),if(widget.reply!=null&&story['own']!=true)TextButton.icon(onPressed:()async{timer?.cancel();final reply=widget.reply!;final selected=Map<String,dynamic>.from(story);Navigator.pop(context);await reply(selected);},icon:const Icon(Icons.reply),label:const Text('Ответить в чате'))]),
 if(!busy&&error==null&&story['own']==true)TextButton.icon(onPressed:viewers,icon:const Icon(Icons.visibility),label:const Text('Просмотры')),
 if(!busy&&error==null&&story['own']!=true)Wrap(children:[for(final emoji in const ['❤️','🔥','👍','😂','😍'])TextButton(onPressed:()=>react(emoji),child:AnimatedScale(scale:reaction==emoji?1.35:1,duration:const Duration(milliseconds:220),curve:Curves.easeOutBack,child:Text(emoji,style:TextStyle(fontSize:24,backgroundColor:reaction==emoji?Colors.white30:null))))]),
 Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[IconButton(onPressed:busy||index==0?null:()=>move(-1),icon:const Icon(Icons.chevron_left,color:Colors.white)),IconButton(onPressed:busy?null:()=>move(1),icon:const Icon(Icons.chevron_right,color:Colors.white))])
 ])));
}
