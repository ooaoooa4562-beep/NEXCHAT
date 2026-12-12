import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:video_player/video_player.dart';
import 'chat_preferences.dart';
import 'attachments.dart';

class CapturedMessage{
 final String name;
 final Uint8List bytes;
 const CapturedMessage(this.name,this.bytes);
}
ResolutionPreset capturePreset(int height)=>switch(height){1080=>ResolutionPreset.veryHigh,720=>ResolutionPreset.high,_=>ResolutionPreset.medium};
RecordConfig voiceConfig(ChatPrefs p)=>RecordConfig(encoder:AudioEncoder.aacLc,numChannels:1,
 sampleRate:p.experimental&&p.newVoice?48000:44100,bitRate:p.experimental&&p.newVoice?96000:64000,
 noiseSuppress:p.experimental&&p.voiceNoise&&Platform.isAndroid);

class MessageCapture extends StatefulWidget{
 final ChatPrefs prefs;
 final bool video;
 final Future<void> Function(CapturedMessage) send;
 const MessageCapture({super.key,required this.prefs,required this.video,required this.send});
 @override State<MessageCapture> createState()=>_MessageCaptureState();
}
class _MessageCaptureState extends State<MessageCapture> with WidgetsBindingObserver{
 CameraController? camera;
 AudioRecorder? recorder;
 Directory? folder;
 String? path,error,metadata;
 Uint8List? bytes;
 bool busy=false,recording=false,closing=false,interrupted=false;
 int seconds=0;
 Timer? timer;
 final stopwatch=Stopwatch();
 ChatPrefs get p=>widget.prefs;
 int get limit=>widget.video?((maxAttachmentBytes*8*.75)/(p.captureBitrate+128000)).floor().clamp(5,40).toInt():60;
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);if(widget.video)initializeCamera();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
   if(state==AppLifecycleState.paused||state==AppLifecycleState.detached){if(recording){interrupted=true;if(!busy)unawaited(finish());}}
 }
 Future<void> initializeCamera()async{
  if(busy)return;
  setState(()=>busy=true);
  CameraController? next;
  try{
   final cameras=await availableCameras();
   if(cameras.isEmpty)throw StateError('No camera');
   final front=cameras.firstWhere((c)=>c.lensDirection==CameraLensDirection.front,orElse:()=>cameras.first);
   for(final fps in <int>{p.captureFps,30}){
    next=CameraController(front,capturePreset(p.captureHeight),enableAudio:true,fps:fps,videoBitrate:p.captureBitrate,audioBitrate:96000);
    try{await next.initialize();break;}catch(_){await next.dispose();next=null;}
   }
   if(next==null)throw StateError('Camera unavailable');
   if(!mounted||closing){await next.dispose();return;}
   camera=next;
  }catch(_){if(mounted)setState(()=>error='Камера недоступна. Проверьте разрешения и параметры.');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> start()async{
  if(busy||recording||bytes!=null)return;
  setState((){busy=true;error=null;interrupted=false;});
  try{
   if(widget.video){
    final c=camera;if(c==null)throw StateError('Camera not initialized');
    await c.startVideoRecording(enablePersistentRecording:false);
   }else{
    recorder??=AudioRecorder();
    if(!await recorder!.hasPermission())throw StateError('Microphone permission');
    if(!mounted||closing)return;
    folder=await Directory.systemTemp.createTemp('nexchat-voice-');
    path='${folder!.path}${Platform.pathSeparator}voice.m4a';
    await recorder!.start(voiceConfig(p),path:path!);
   }
   if(!mounted||closing){await discard();return;}
   stopwatch..reset()..start();
   setState(()=>recording=true);
   timer=Timer.periodic(const Duration(milliseconds:250),(_){
    if(!mounted)return;
    if(seconds!=stopwatch.elapsed.inSeconds)setState(()=>seconds=stopwatch.elapsed.inSeconds);
    if(seconds>=limit&&!busy)unawaited(finish());
   });
  }catch(e){
    await discard();
    if(mounted)setState(()=>error='Не удалось начать запись. Проверьте разрешения. (${e is PlatformException?e.code:e.runtimeType})');
   }
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> finish()async{
  if(busy||!recording)return;
  setState(()=>busy=true);timer?.cancel();stopwatch.stop();
  try{
   if(widget.video){path=(await camera!.stopVideoRecording()).path;}else{path=await recorder!.stop();}
   final output=path;
   if(output==null||interrupted||closing)throw StateError('Recording interrupted');
   final file=File(output);
   if(await file.length()>maxAttachmentBytes)throw StateError('File limit');
   final captured=await boundedRead(file.openRead(),maxAttachmentBytes);
   if(captured.isEmpty)throw StateError('Empty recording');
   String details='Размер: ${(captured.length/1024).round()} КиБ';
   if(widget.video){
    try{
     final m=await const MethodChannel('nexchat/capture').invokeMapMethod<String,dynamic>('metadata',{'path':output});
     if(m!=null){
      final fps=(m['fps'] as num).toStringAsFixed(1),rate=((m['bitrate'] as num)/1000000).toStringAsFixed(2);
      details='Фактически: ${m['width']}×${m['height']} · $fps FPS · $rate Мбит/с (видео)';
     }
    }catch(_){details='Фактические FPS и битрейт измерить не удалось. $details';}
   }
   if(mounted&&!closing)setState((){bytes=captured;metadata=details;});
  }catch(_){if(mounted)setState(()=>error='Запись прервана, не сохранена или превышает 8 МиБ.');}
  finally{await removeOutput();if(mounted)setState((){recording=false;busy=false;});}
 }
 Future<void> removeOutput()async{
  final file=path;path=null;
  try{if(file!=null&&await File(file).exists())await File(file).delete();}catch(_){}
  final dir=folder;folder=null;
  try{if(dir!=null&&await dir.exists())await dir.delete(recursive:true);}catch(_){}
 }
 Future<void> discard()async{
  timer?.cancel();
  try{if(camera?.value.isRecordingVideo==true){path=(await camera!.stopVideoRecording()).path;}}catch(_){}
  try{if(recorder!=null&&await recorder!.isRecording())await recorder!.cancel();}catch(_){}
  await removeOutput();
 }
 Future<void> sendRecording()async{
   final data=bytes;
   if(busy||data==null)return;
   setState((){busy=true;error=null;});
   try{
     final stamp=DateTime.now().millisecondsSinceEpoch;
     await widget.send(CapturedMessage(widget.video?'nex-video-$stamp.mp4':'nex-voice-$stamp.m4a',data));
     if(mounted)Navigator.pop(context);
   }catch(e){
     if(mounted)setState(()=>error='Не удалось отправить запись. $e');
   }finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> cleanup()async{
  await discard();try{await camera?.dispose();}catch(_){}try{await recorder?.dispose();}catch(_){}
 }
 @override void dispose(){closing=true;WidgetsBinding.instance.removeObserver(this);timer?.cancel();unawaited(cleanup());super.dispose();}
 @override Widget build(BuildContext context)=>PopScope(canPop:!busy,child:Scaffold(
  appBar:AppBar(title:Text(widget.video?'Видеосообщение':'Голосовое сообщение')),
  body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
   if(widget.video&&camera?.value.isInitialized==true&&bytes==null)SizedBox(width:240,height:240,child:ClipOval(child:OverflowBox(maxWidth:360,maxHeight:360,child:CameraPreview(camera!)))),
   if(!widget.video)Icon(recording?Icons.mic:Icons.mic_none,size:80,color:recording?Colors.red:null),
   const SizedBox(height:16),
   if(widget.video)Text('Цель: ${p.captureHeight}p · ${p.captureFps} FPS · ${p.captureBitrate/1000000} Мбит/с'),
   Text('Лимит записи: $limit сек.'),
   if(recording)Text('Запись: $seconds сек.',style:Theme.of(context).textTheme.headlineSmall),
   if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),
   if(metadata!=null)Text(metadata!,textAlign:TextAlign.center),
   if(bytes==null)FilledButton.icon(onPressed:busy||widget.video&&camera==null?null:recording?finish:start,icon:Icon(recording?Icons.stop:Icons.fiber_manual_record),label:Text(recording?'Остановить':'Начать запись')),
   if(bytes!=null)...[
    FilledButton.icon(onPressed:busy?null:sendRecording,icon:const Icon(Icons.send),label:const Text('Отправить зашифрованное сообщение')),
    TextButton(onPressed:busy?null:()=>setState((){bytes=null;metadata=null;seconds=0;}),child:const Text('Перезаписать'))
   ],
   TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Отмена'))
  ]))))));
}

bool isRecordedVoice(String name)=>RegExp(r'^nex-voice-\d+\.m4a$').hasMatch(name);
bool isRecordedVideo(String name)=>RegExp(r'^nex-video-\d+\.mp4$').hasMatch(name);
class RecordedPlayback extends StatefulWidget{
 final Uint8List bytes;
 final bool video;
 const RecordedPlayback({super.key,required this.bytes,required this.video});
 @override State<RecordedPlayback> createState()=>_RecordedPlaybackState();
}
class _RecordedPlaybackState extends State<RecordedPlayback>{
 Directory? dir;
 VideoPlayerController? video;
 AudioPlayer? audio;
 bool ready=false,playing=false;
 String? error;
 Duration pos=Duration.zero,total=Duration.zero;
 final subs=<StreamSubscription<dynamic>>[];
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  try{
   final folder=await Directory.systemTemp.createTemp('nexchat-play-');
   if(!mounted){await folder.delete(recursive:true);return;}
   dir=folder;
   final file=File('${folder.path}${Platform.pathSeparator}clip.${widget.video?'mp4':'m4a'}');
   await file.writeAsBytes(widget.bytes,flush:true);
   if(!mounted)return;
   if(widget.video){
    final c=VideoPlayerController.file(file);video=c;await c.initialize();if(!mounted)return;
    c.addListener(videoUpdate);total=c.value.duration;
   }else{
    final a=AudioPlayer();audio=a;
    subs.add(a.onPositionChanged.listen((v){if(mounted)setState(()=>pos=v);}));
    subs.add(a.onDurationChanged.listen((v){if(mounted)setState(()=>total=v);}));
    subs.add(a.onPlayerStateChanged.listen((v){if(mounted)setState(()=>playing=v==PlayerState.playing);}));
    await a.setSource(DeviceFileSource(file.path));
   }
   if(mounted)setState(()=>ready=true);
  }catch(_){if(mounted)setState(()=>error='Не удалось воспроизвести запись');}
 }
 void videoUpdate(){final v=video?.value;if(mounted&&v!=null)setState((){pos=v.position;total=v.duration;playing=v.isPlaying;});}
 Future<void> toggle()async{
  try{if(video!=null){if(playing){await video!.pause();}else{if(pos>=total)await video!.seekTo(Duration.zero);await video!.play();}}else if(audio!=null){if(playing){await audio!.pause();}else{await audio!.resume();}}}
  catch(_){if(mounted)setState(()=>error='Ошибка воспроизведения');}
 }
 Future<void> seek(double value)async{final d=Duration(milliseconds:value.round());if(video!=null){await video!.seekTo(d);}else{await audio?.seek(d);}}
 Future<void> cleanup()async{for(final s in subs){await s.cancel();}try{await video?.dispose();}catch(_){}try{await audio?.dispose();}catch(_){}try{await dir?.delete(recursive:true);}catch(_){}}
 @override void dispose(){video?.removeListener(videoUpdate);unawaited(cleanup());super.dispose();}
 @override Widget build(BuildContext context)=>SafeArea(child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
 if(error!=null)Text(error!)else if(!ready)const CircularProgressIndicator()else...[
 if(video!=null)SizedBox(width:240,height:240,child:ClipOval(child:FittedBox(fit:BoxFit.cover,child:SizedBox(width:video!.value.size.width,height:video!.value.size.height,child:VideoPlayer(video!))))),
 if(!widget.video)const Icon(Icons.graphic_eq,size:48),
 Slider(value:pos.inMilliseconds.toDouble().clamp(0,total.inMilliseconds>0?total.inMilliseconds.toDouble():1.0).toDouble(),max:total.inMilliseconds>0?total.inMilliseconds.toDouble():1,onChanged:total.inMilliseconds>0?seek:null),
 IconButton(onPressed:toggle,iconSize:42,icon:Icon(playing?Icons.pause:Icons.play_arrow))
 ],
 TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Закрыть'))
 ])));
}
