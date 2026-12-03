import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'attachments.dart';

class ProfileApi {
 final String base,token;
 const ProfileApi(this.base,this.token);
 Uri uri(String path,[Map<String,String>? query]){
  final u=Uri.parse('$base$path').replace(queryParameters:query);
  if(u.scheme!='https')throw StateError('HTTPS required');
  return u;
 }
 Map<String,String> get headers=>{'Authorization':'Bearer $token','Content-Type':'application/json'};
 Future<dynamic> request(String path,{String method='GET',Map<String,dynamic>? body}) async{
  final r=await (method=='PUT'?http.put(uri(path),headers:headers,body:jsonEncode(body??{})):method=='POST'?http.post(uri(path),headers:headers,body:jsonEncode(body??{})):method=='DELETE'?http.delete(uri(path),headers:headers):http.get(uri(path),headers:headers )).timeout(Duration(seconds:path=='/nex-ai/rewrite'?50:30));
  if(r.statusCode<200||r.statusCode>=300)throw StateError('Ошибка сервера: ${r.statusCode}');
  return jsonDecode(r.body);
 }
 Future<void> upload(String title,String artist,List<int> bytes) async{
  final r=await http.post(uri('/profile/music',{'title':title,'artist':artist}),headers:{'Authorization':'Bearer $token','Content-Type':'audio/mpeg'},body:bytes).timeout(const Duration(seconds:90));
  if(r.statusCode!=201)throw StateError('Загрузка: ${r.statusCode}');
 }
 Future<Directory> download(String id) async{
  final client=HttpClient()..connectionTimeout=const Duration(seconds:15);
  Directory? dir;
  try{
   final req=await client.getUrl(uri('/profile/music/$id/audio'));
   req.followRedirects=false;
   req.headers.set('Authorization','Bearer $token');
   final response=await req.close().timeout(const Duration(seconds:30));
   if(response.statusCode!=200)throw StateError('Трек недоступен');
   final bytes=await boundedRead(response,maxAttachmentBytes).timeout(const Duration(seconds:60));
   dir=await Directory.systemTemp.createTemp('nexchat-music-');
   await File('${dir.path}${Platform.pathSeparator}track.mp3').writeAsBytes(bytes,flush:true);
   return dir;
  }catch(_){await dir?.delete(recursive:true);rethrow;}
  finally{client.close(force:true);}
 }
}
class ProfilePlayer extends StatefulWidget{
 final ProfileApi api;
 final List<dynamic> tracks;
 final bool own;
 final VoidCallback? changed;
 const ProfilePlayer({super.key,required this.api,required this.tracks,this.own=false,this.changed});
 @override State<ProfilePlayer> createState()=>_ProfilePlayerState();
}
class _ProfilePlayerState extends State<ProfilePlayer>{
 final player=AudioPlayer();
 final subscriptions=<StreamSubscription<dynamic>>[];
 int index=0;
 bool busy=false,playing=false,repeat=false;
 Duration position=Duration.zero,duration=Duration.zero;
 Directory? temp;
 String? error;
 @override void initState(){
  super.initState();
  subscriptions.add(player.onPositionChanged.listen((v){if(mounted)setState(()=>position=v);}));
  subscriptions.add(player.onDurationChanged.listen((v){if(mounted)setState(()=>duration=v);}));
  subscriptions.add(player.onPlayerStateChanged.listen((v){if(mounted)setState(()=>playing=v==PlayerState.playing);}));
  subscriptions.add(player.onPlayerComplete.listen((_){if(mounted&&!repeat&&!busy){if(index+1<widget.tracks.length){play(index+1);}else{setState(()=>playing=false);}}}));
 }
 Future<void> play(int i) async{
  if(busy||i<0||i>=widget.tracks.length)return;
  setState((){busy=true;error=null;});
  try{
   await player.stop();await temp?.delete(recursive:true);temp=null;
   final dir=await widget.api.download(widget.tracks[i]['id'].toString());
   if(!mounted){await dir.delete(recursive:true);return;}
   temp=dir;setState((){index=i;position=Duration.zero;duration=Duration.zero;});
   await player.setReleaseMode(repeat?ReleaseMode.loop:ReleaseMode.release);
   await player.play(DeviceFileSource('${dir.path}${Platform.pathSeparator}track.mp3'));
  }catch(_){if(mounted)setState(()=>error='Не удалось воспроизвести MP3');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> toggle() async{
  if(busy)return;
  try{if(playing){await player.pause();}else if(temp!=null&&player.state==PlayerState.paused){await player.resume();}else{await play(index);}}
  catch(_){if(mounted)setState(()=>error='Ошибка воспроизведения');}
 }
 Future<void> copy() async{
  final agreed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Добавить в профиль?'),content:const Text('Трек будет доступен участникам ваших чатов. Добавляйте только музыку, которой имеете право делиться.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Добавить'))]));
  if(agreed!=true||!mounted)return;
  setState(()=>busy=true);
  try{await widget.api.request('/profile/music/${widget.tracks[index]['id']}/copy',method:'POST');if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Музыка добавлена в профиль')));widget.changed?.call();}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 String fmt(Duration d)=>'${d.inMinutes}:${(d.inSeconds%60).toString().padLeft(2,'0')}';
 Future<void> cleanup() async{for(final s in subscriptions){await s.cancel();}await player.dispose();try{await temp?.delete(recursive:true);}catch(_){}}
 @override void dispose(){unawaited(cleanup());super.dispose();}
 @override Widget build(BuildContext context){
  if(widget.tracks.isEmpty)return const SizedBox.shrink();
  final track=widget.tracks[index],max=duration.inMilliseconds.toDouble();
  return SafeArea(child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
   Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(track['title'].toString(),style:Theme.of(context).textTheme.titleLarge),Text(track['artist'].toString())])),const Icon(Icons.album,size:56)]),
   Slider(value:position.inMilliseconds.toDouble().clamp(0,max>0?max:1).toDouble(),max:max>0?max:1,onChanged:busy||max==0?null:(v)=>player.seek(Duration(milliseconds:v.round()))),
   Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(fmt(position)),Text(fmt(duration))]),
   Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
    IconButton(onPressed:busy?null:()async{setState(()=>repeat=!repeat);await player.setReleaseMode(repeat?ReleaseMode.loop:ReleaseMode.release);},color:repeat?Theme.of(context).colorScheme.primary:null,icon:const Icon(Icons.repeat)),
    IconButton(onPressed:busy||index==0?null:()=>play(index-1),icon:const Icon(Icons.skip_previous)),
    IconButton(iconSize:48,onPressed:busy?null:toggle,icon:Icon(playing?Icons.pause:Icons.play_arrow)),
    IconButton(onPressed:busy||index+1>=widget.tracks.length?null:()=>play(index+1),icon:const Icon(Icons.skip_next)),
    PopupMenuButton<int>(enabled:!busy,onSelected:play,itemBuilder:(_)=>[for(var i=0;i<widget.tracks.length;i++)PopupMenuItem(value:i,child:Text(widget.tracks[i]['title'].toString()))])
   ]),
   if(!widget.own)SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:busy?null:copy,icon:const Icon(Icons.library_music),label:const Text('Добавить в профиль'))),
   if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!)
  ])));
 }
}

class OwnMusic extends StatefulWidget{
 final ProfileApi api;
 const OwnMusic({super.key,required this.api});
 @override State<OwnMusic> createState()=>_OwnMusicState();
}
class _OwnMusicState extends State<OwnMusic>{
 List<dynamic> tracks=[];bool busy=false;String? error;
 @override void initState(){super.initState();load();}
 Future<void> load() async{
  setState(()=>busy=true);
  try{final result=await widget.api.request('/profile/music') as List;if(mounted)setState((){tracks=result;error=null;});}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> add() async{
  final pick=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['mp3'],withData:false);
  if(pick==null||!mounted)return;
  final file=pick.xFiles.single;
  if(await file.length()>maxAttachmentBytes){if(mounted)setState(()=>error='Максимум 8 МиБ на трек');return;}
  if(!mounted)return;
  final title=TextEditingController(text:file.name.replaceFirst(RegExp(r'\.mp3$',caseSensitive:false),'')),artist=TextEditingController();
  final metadata=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(title:const Text('Музыка профиля'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:title,maxLength:120,decoration:const InputDecoration(labelText:'Название')),TextField(controller:artist,maxLength:120,decoration:const InputDecoration(labelText:'Исполнитель')),const Text('Трек доступен участникам ваших чатов. Загружайте только музыку, которой имеете право делиться.')]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,[title.text.trim(),artist.text.trim()]),child:const Text('Опубликовать'))]));
  title.dispose();artist.dispose();
  if(metadata==null||!mounted||metadata[0].isEmpty)return;
  setState(()=>busy=true);
  try{await widget.api.upload(metadata[0],metadata[1],await boundedRead(file.openRead(),maxAttachmentBytes));await load();}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> remove(dynamic t) async{
  setState(()=>busy=true);
  try{await widget.api.request('/profile/music/${t['id']}',method:'DELETE');await load();}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Музыка в профиле')),body:ListView(padding:const EdgeInsets.all(16),children:[
  const Text('До пяти MP3, каждый до 8 МиБ. Музыка профиля не является приватной E2EE-перепиской.'),
  if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),
  for(final t in tracks)ListTile(leading:const Icon(Icons.music_note),title:Text(t['title'].toString()),subtitle:Text(t['artist'].toString()),trailing:IconButton(onPressed:busy?null:()=>remove(t),icon:const Icon(Icons.delete_outline))),
  FilledButton(onPressed:busy||tracks.length>=5?null:add,child:const Text('Добавить трек')),
  if(tracks.isNotEmpty)TextButton(onPressed:busy?null:()=>showModalBottomSheet(context:context,isScrollControlled:true,builder:(_)=>ProfilePlayer(api:widget.api,tracks:tracks,own:true)),child:const Text('Открыть плеер'))
 ]));
}
