import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'chat_preferences.dart';

class DoneAction extends StatelessWidget {
  final bool blue,circle,dirty;
  final VoidCallback? onPressed;
  const DoneAction({super.key,required this.blue,required this.circle,required this.dirty,required this.onPressed});
  @override Widget build(BuildContext context){
    if(!blue&&!dirty)return const SizedBox.shrink();
    final action=dirty?onPressed:null;
    final foreground=Theme.of(context).brightness==Brightness.dark?Colors.white:Colors.black87;
    final color=blue?const Color(0xff2296df):Colors.transparent;
    final style=ButtonStyle(backgroundColor:WidgetStatePropertyAll(color),foregroundColor:WidgetStatePropertyAll(blue?Colors.white:foreground),shape:WidgetStatePropertyAll(circle?const CircleBorder():RoundedRectangleBorder(borderRadius:BorderRadius.circular(20))));
    return Padding(padding:const EdgeInsets.only(right:8),child:Opacity(opacity:action==null ? 0.45 : 1.0,child:circle?IconButton(style:style,tooltip:'Готово',onPressed:action,icon:const Icon(Icons.check)):TextButton(style:style,onPressed:action,child:const Text('Готово'))));
  }
}

class ExperimentalSettings extends StatefulWidget{
 final ChatPrefs prefs;
 final String section;
 const ExperimentalSettings({super.key,required this.prefs,required this.section});
 @override State<ExperimentalSettings> createState()=>_ExperimentalSettingsState();
}
class _ExperimentalSettingsState extends State<ExperimentalSettings>{
 ChatPrefs get p=>widget.prefs;
 bool preview=true,busy=false;
 Future<void> change(VoidCallback fn)async{
   if(busy)return;
   setState((){fn();busy=true;});
   try{await p.save();}
   catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось сохранить настройки')));}
   finally{if(mounted)setState(()=>busy=false);}
 }
 Widget group(String label,List<Widget> children)=>Card(margin:const EdgeInsets.only(bottom:14),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18)),clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
  Padding(padding:const EdgeInsets.all(18),child:Text(label,style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w600))),
  for(var i=0;i<children.length;i++)...[if(i>0)const Divider(height:1),children[i]]
 ]));
 Widget option(String label,bool selected,VoidCallback fn)=>ListTile(title:Text(label),trailing:Icon(selected?Icons.radio_button_checked:Icons.radio_button_unchecked,color:selected?Theme.of(context).colorScheme.primary:null),onTap:busy?null:fn);
 Widget choice(String label,int value,Map<int,String> values,ValueChanged<int> set)=>ListTile(title:Text(label),trailing:Text(values[value]!,style:TextStyle(color:Theme.of(context).colorScheme.primary)),onTap:busy||!Platform.isAndroid?null:()async{
   final n=await showDialog<int>(context:context,builder:(c)=>SimpleDialog(title:Text(label),children:[for(final v in values.entries)SimpleDialogOption(onPressed:()=>Navigator.pop(c,v.key),child:Text(v.value))]));
   if(n!=null&&mounted)await change(()=>set(n));
 });
 @override Widget build(BuildContext context){
 final header=widget.section=='header',voice=widget.section=='voice';
 return Scaffold(appBar:AppBar(title:Text(header?'Панель заголовка':voice?'Голосовые сообщения':'Видеосообщения'),actions:[if(header)DoneAction(blue:p.doneBlue,circle:p.doneCircle,dirty:preview,onPressed:()=>Navigator.pop(context))]),body:ListView(padding:const EdgeInsets.all(14),children:[
 if(header)...[
 group('Цвет кнопки «Готово»',[option('Синий',p.doneBlue,()=>change(()=>p.doneBlue=true)),option('Белый',!p.doneBlue,()=>change(()=>p.doneBlue=false))]),
 const Padding(padding:EdgeInsets.all(10),child:Text('Белая кнопка появляется только при несохранённых изменениях. Синяя отображается всегда, но неактивна без изменений. В светлой теме используется тёмный контрастный цвет.')),
 group('Форма кнопки «Готово»',[option('Круг с галочкой',p.doneCircle,()=>change(()=>p.doneCircle=true)),option('Текст',!p.doneCircle,()=>change(()=>p.doneCircle=false))]),
 group('Предпросмотр',[SwitchListTile(title:const Text('Несохранённые изменения'),value:preview,onChanged:(v)=>setState(()=>preview=v))]),
 const Padding(padding:EdgeInsets.all(10),child:Text('Переключатель меняет только предпросмотр. Выбранный вид применяется к кнопке сохранения профиля.'))
 ]else if(voice)...[
 group('Параметры записи',[
 SwitchListTile(title:const Text('Использовать новый режим записи'),subtitle:const Text('AAC, 48 кГц / 96 кбит/с вместо 44,1 кГц / 64 кбит/с'),value:p.newVoice,onChanged:busy?null:(v)=>change(()=>p.newVoice=v)),
 SwitchListTile(title:const Text('Шумоподавление'),subtitle:Text(Platform.isAndroid?'Системное Android, зависит от устройства':'Недоступно на этой платформе'),value:Platform.isAndroid&&p.voiceNoise,onChanged:busy||!Platform.isAndroid?null:(v)=>change(()=>p.voiceNoise=v))
 ]),
 const Padding(padding:EdgeInsets.all(10),child:Text('Используется системная обработка микрофона. RNNoise пока не подключён.'))
 ]else...[
 group('Параметры записи',[
 choice('Разрешение выхода',p.videoResolution,const {480:'480p',720:'720p',1080:'1080p'},(v)=>p.videoResolution=v),
 choice('Разрешение камеры',p.cameraResolution,const {480:'Среднее',720:'Высокое',1080:'Очень высокое'},(v)=>p.cameraResolution=v),
 choice('Частота кадров',p.videoFps,const {30:'30 FPS',60:'60 FPS'},(v)=>p.videoFps=v),
 choice('Битрейт видео',p.videoBitrate,const {600000:'0.6 Mbps',1200000:'1.2 Mbps',2000000:'2 Mbps',4000000:'4 Mbps'},(v)=>p.videoBitrate=v)
 ]),
 Padding(padding:const EdgeInsets.all(10),child:Text(Platform.isAndroid?'Целевое разрешение: ${p.captureResolution}p (ограничено меньшим из двух параметров). Частота кадров и битрейт передаются кодировщику; камера может выбрать поддерживаемый режим. После записи показываются фактические параметры.':'Запись с камеры пока поддерживается только на Android.'))
 ]
 ]));
 }
}
