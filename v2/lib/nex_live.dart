import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:camera/camera.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'profile_music.dart';
import 'social_extras.dart';

class NexLive extends StatefulWidget{
 final ProfileApi api;
 const NexLive({super.key,required this.api});
 @override State<NexLive> createState()=>_NexLiveState();
}
class _NexLiveState extends State<NexLive>{
 List<dynamic> rooms=[];bool busy=false;String? error;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  if(busy)return;setState(()=>busy=true);
  try{final d=await widget.api.request('/live') as List;if(mounted)setState((){rooms=d;error=null;});}
  catch(_){if(mounted)setState(()=>error='Эфиры недоступны');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> host()async{
  await Navigator.push(context,MaterialPageRoute(builder:(_)=>LiveHost(api:widget.api)));
  if(mounted)await load();
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('NEX Live')),body:RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.all(16),physics:const AlwaysScrollableScrollPhysics(),children:[
 const Text('Эксперимент: живые кадры камеры через интернет примерно раз в 3 секунды, без звука. Максимум 10 минут. Это не полноценный видеопоток.'),
 FilledButton.icon(onPressed:!busy&&Platform.isAndroid?host:null,icon:const Icon(Icons.videocam_outlined),label:const Text('Создать эфир')),
 if(!Platform.isAndroid)const Text('Создание эфира доступно на Android.'),
 TextButton(onPressed:busy?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CloseFriendsScreen(api:widget.api))),child:const Text('Близкие друзья')),
 for(final r in rooms)ListTile(leading:const Icon(Icons.sensors,color:Colors.red),title:Text(r['title'].toString()),subtitle:Text('@${r['username']}'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>LiveWatch(api:widget.api,id:r['id'].toString(),title:r['title'].toString())))),
 if(!busy&&rooms.isEmpty&&error==null)const Text('Нет доступных эфиров'),
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),TextButton(onPressed:busy?null:load,child:const Text('Обновить'))
 ])));
}

class LiveHost extends StatefulWidget{
 final ProfileApi api;
 const LiveHost({super.key,required this.api});
 @override State<LiveHost> createState()=>_LiveHostState();
}
class _LiveHostState extends State<LiveHost> with WidgetsBindingObserver{
 final title=TextEditingController();
 CameraController? camera;
 String audience='close';String? room,error;
 bool busy=false,capturing=false,closed=false;
 int generation=0;
 Timer? timer,limit;
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  if(state==AppLifecycleState.paused||state==AppLifecycleState.detached){unawaited(stop());}
 }
 Future<void> start()async{
  if(busy||room!=null||title.text.trim().isEmpty)return;
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Начать прямой эфир?'),content:Text('Кадры камеры будут видны ${audience=='close'?'близким друзьям':'участникам ваших чатов'}. Не показывайте личные данные, адрес или людей без их согласия. Зрители могут сохранять кадры.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Начать'))]));
  if(yes!=true||!mounted)return;
  final g=++generation;setState(()=>busy=true);
  CameraController? next;
  String? created;
  try{
   final cameras=await availableCameras();
   if(cameras.isEmpty)throw StateError('No camera');
   next=CameraController(cameras.firstWhere((c)=>c.lensDirection==CameraLensDirection.front,orElse:()=>cameras.first),ResolutionPreset.low,enableAudio:false);
   await next.initialize();
   if(!mounted||closed||g!=generation)return;
   final r=await widget.api.request('/live',method:'POST',body:{'title':title.text.trim(),'audience':audience}) as Map;
   created=r['id'].toString();
   if(!mounted||closed||g!=generation)return;
   setState((){room=created;camera=next;error=null;});
   next=null;created=null;
   timer=Timer.periodic(const Duration(seconds:3),(_)=>frame());
   limit=Timer(const Duration(minutes:10),()=>stop());
   unawaited(frame());
  }catch(_){if(mounted)setState(()=>error='Не удалось начать эфир. Проверьте камеру и сеть.');}
  finally{
   try{await next?.dispose();}catch(_){}
   if(created!=null){try{await widget.api.request('/live/$created',method:'DELETE');}catch(_){}}
   if(mounted)setState(()=>busy=false);
  }
 }
 Future<void> frame()async{
  final id=room,c=camera,g=generation;
  if(capturing||id==null||c==null||closed)return;
  capturing=true;
  XFile? file;
  try{
   file=await c.takePicture();
   if(!mounted||closed||g!=generation)return;
   if(await file.length()>4*1024*1024)throw StateError('Frame too large');
   final source=img.decodeImage(await file.readAsBytes());
   if(source==null||source.width*source.height>1000000)throw StateError('Invalid frame');
   final resized=source.width>source.height?img.copyResize(source,width:320):img.copyResize(source,height:320);
   final bytes=img.encodeJpg(resized,quality:50);
   if(bytes.length>65536||closed||g!=generation)return;
   final response=await http.put(widget.api.uri('/live/$id/frame'),headers:{'Authorization':'Bearer ${widget.api.token}','Content-Type':'image/jpeg'},body:bytes).timeout(const Duration(seconds:12));
   if(response.statusCode!=200)throw StateError('Frame rejected');
  }catch(_){if(mounted&&!closed&&g==generation){setState(()=>error='Эфир прерван. Проверьте соединение.');unawaited(stop());}}
  finally{try{if(file!=null)await File(file.path).delete();}catch(_){}capturing=false;}
 }
 Future<void> stop()async{
  generation++;timer?.cancel();limit?.cancel();
  final id=room,c=camera;room=null;camera=null;
  if(mounted&&!closed)setState(()=>busy=false);
  try{await c?.dispose();}catch(_){}
  if(id!=null){try{await widget.api.request('/live/$id',method:'DELETE');}catch(_){}}
 }
 @override void dispose(){closed=true;WidgetsBinding.instance.removeObserver(this);title.dispose();unawaited(stop());super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Мой эфир')),body:ListView(padding:const EdgeInsets.all(16),children:[
 if(camera?.value.isInitialized==true)SizedBox(height:280,child:CameraPreview(camera!)),
 if(room!=null)const Center(child:Text('🔴 В ЭФИРЕ · без звука')),
 TextField(controller:title,maxLength:80,enabled:!busy&&room==null,decoration:const InputDecoration(labelText:'Название эфира')),
 DropdownButton<String>(value:audience,isExpanded:true,items:const [DropdownMenuItem(value:'close',child:Text('Близкие друзья')),DropdownMenuItem(value:'chats',child:Text('Участники чатов'))],onChanged:busy||room!=null?null:(v)=>setState(()=>audience=v!)),
 if(room==null)FilledButton(onPressed:busy?null:start,child:const Text('Начать эфир'))else FilledButton(onPressed:stop,child:const Text('Завершить эфир')),
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!)
 ]));
}
class LiveWatch extends StatefulWidget{
 final ProfileApi api;final String id,title;
 const LiveWatch({super.key,required this.api,required this.id,required this.title});
 @override State<LiveWatch> createState()=>_LiveWatchState();
}
class _LiveWatchState extends State<LiveWatch> with WidgetsBindingObserver{
 Timer? timer;
 bool loading=false,ended=false,foreground=true;
 Uint8List? bytes;
 String? error;
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);load();timer=Timer.periodic(const Duration(seconds:3),(_)=>load());}
 @override void didChangeAppLifecycleState(AppLifecycleState state){foreground=state==AppLifecycleState.resumed;if(!foreground&&mounted)setState(()=>bytes=null);}
 Future<void> load()async{
  if(!foreground||loading||ended)return;loading=true;
  try{
   final r=await http.get(widget.api.uri('/live/${widget.id}/frame'),headers:widget.api.headers).timeout(const Duration(seconds:12));
   if(!mounted||!foreground)return;
   if(r.statusCode==404){timer?.cancel();setState((){ended=true;bytes=null;error='Эфир завершён или недоступен';});return;}
   if(r.statusCode==204){setState(()=>bytes=null);return;}
   if(r.statusCode!=200||r.bodyBytes.length>65536)throw StateError('Frame unavailable');
   setState((){bytes=r.bodyBytes;error=null;});
  }catch(_){if(mounted)setState((){bytes=null;error='Соединение потеряно';});}
  finally{loading=false;}
 }
 @override void dispose(){timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.title)),body:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
  const Text('NEX Live · экспериментальный эфир без звука'),
  if(bytes!=null)Flexible(child:Image.memory(bytes!,gaplessPlayback:true,fit:BoxFit.contain))else Text(error??'Ожидание кадра'),
  TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Выйти'))
 ])));
}
