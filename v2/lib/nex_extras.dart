import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'chat_preferences.dart';
import 'profile_music.dart';
import 'local_lock.dart';

class NexStudio extends StatefulWidget{
 final ChatPrefs prefs;
 const NexStudio({super.key,required this.prefs});
 @override State<NexStudio> createState()=>_NexStudioState();
}
class _NexStudioState extends State<NexStudio>{
 late final TextEditingController accent,background,end;
 late bool gradient;
 bool busy=false;
 String? error;
 ChatPrefs get p=>widget.prefs;
 String hex(int n)=>(n&0xffffff).toRadixString(16).padLeft(6,'0').toUpperCase();
 int? parse(String value){final s=value.trim().replaceFirst('#','');if(!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(s))return null;return 0xff000000|int.parse(s,radix:16);}
 @override void initState(){super.initState();accent=TextEditingController(text:hex(p.customAccent??ChatPrefs.colors[p.color]));background=TextEditingController(text:hex(p.customBackground??ChatPrefs.backgrounds[p.wall]));end=TextEditingController(text:hex(p.gradientEnd??0xff8b5cf6));gradient=p.useGradient;}
 @override void dispose(){accent.dispose();background.dispose();end.dispose();super.dispose();}
 Future<void> save(bool reset)async{
  final a=parse(accent.text),b=parse(background.text),c=parse(end.text);
  if(!reset&&(a==null||b==null||c==null)){setState(()=>error='Введите цвета HEX из шести символов');return;}
  setState(()=>busy=true);
  p.customAccent=reset?null:a;p.customBackground=reset?null:b;p.gradientEnd=reset?null:c;p.useGradient=!reset&&gradient;
  try{await p.save();if(mounted)Navigator.pop(context);}
  catch(_){if(mounted)setState(()=>error='Не удалось сохранить тему');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> exportTheme()async{
  if([accent.text,background.text,end.text].any((v)=>parse(v)==null)){setState(()=>error='Проверьте HEX-цвета');return;}
  await Clipboard.setData(ClipboardData(text:jsonEncode({'v':1,'accent':hex(parse(accent.text)!),'background':hex(parse(background.text)!),'end':hex(parse(end.text)!),'gradient':gradient})));
  if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Код темы скопирован')));
 }
 Future<void> importTheme()async{
  try{
   final text=(await Clipboard.getData(Clipboard.kTextPlain))?.text??'';
   if(text.length>512)throw const FormatException();
   final d=jsonDecode(text);
   if(d is! Map||d['v']!=1||d['gradient'] is! bool||['accent','background','end'].any((k)=>d[k] is! String||parse(d[k] as String)==null))throw const FormatException();
   if(mounted)setState((){accent.text=hex(parse(d['accent'] as String)!);background.text=hex(parse(d['background'] as String)!);end.text=hex(parse(d['end'] as String)!);gradient=d['gradient'] as bool;error=null;});
  }catch(_){if(mounted)setState(()=>error='В буфере нет корректного кода темы');}
 }
 Widget field(String title,TextEditingController c)=>TextField(controller:c,maxLength:7,decoration:InputDecoration(labelText:title,prefixText:'#'),onChanged:(_)=>setState((){}));
 @override Widget build(BuildContext context){
 final a=Color(parse(accent.text)??0xff279bd8),b=Color(parse(background.text)??0xff15212c),c=Color(parse(end.text)??0xff8b5cf6);
 final dark=ThemeData.estimateBrightnessForColor(a)==Brightness.dark||gradient;
 return Scaffold(appBar:AppBar(title:const Text('NEX Studio')),body:ListView(padding:const EdgeInsets.all(20),children:[
  Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:b,borderRadius:BorderRadius.circular(18)),child:Align(alignment:Alignment.centerRight,child:Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:a,gradient:gradient?LinearGradient(colors:[a,c]):null,borderRadius:BorderRadius.circular(p.radius)),child:Text('Моя собственная тема ✨',style:TextStyle(color:dark?Colors.white:Colors.black,fontSize:p.size))))),
  field('Цвет сообщений',accent),field('Фон чата (без обоев)',background),
  SwitchListTile(title:const Text('Градиент сообщений'),value:gradient,onChanged:(v)=>setState(()=>gradient=v)),
  if(gradient)field('Второй цвет градиента',end),
  const Text('Тема сохраняется на этом устройстве. Обои из галереи имеют приоритет над фоном.'),
  if(error!=null)Text(error!),if(busy)const LinearProgressIndicator(),
  FilledButton(onPressed:busy?null:()=>save(false),child:const Text('Применить тему')),
  TextButton(onPressed:busy?null:exportTheme,child:const Text('Скопировать код темы')),
  TextButton(onPressed:busy?null:importTheme,child:const Text('Импортировать тему из буфера')),
  TextButton(onPressed:busy?null:()=>save(true),child:const Text('Сбросить собственные цвета'))
 ]));
 }
}

class NexGames extends StatefulWidget{
 const NexGames({super.key});
 @override State<NexGames> createState()=>_NexGamesState();
}
class _NexGamesState extends State<NexGames>{
 final board=List<String>.filled(9,'');
 String turn='X';
 static const wins=[[0,1,2],[3,4,5],[6,7,8],[0,3,6],[1,4,7],[2,5,8],[0,4,8],[2,4,6]];
 String? get winner{
  for(final w in wins){if(board[w.first].isNotEmpty&&w.every((i)=>board[i]==board[w.first]))return board[w.first];}
  return board.every((x)=>x.isNotEmpty)?'draw':null;
 }
 void move(int i){if(board[i].isNotEmpty||winner!=null)return;setState((){board[i]=turn;turn=turn=='X'?'O':'X';});}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('NEX Games')),body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:380),child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
 const Text('Крестики-нолики · два игрока на одном устройстве'),
 const SizedBox(height:12),
 Text(winner=='draw'?'Ничья':winner!=null?'Победитель: $winner':'Ход: $turn',style:Theme.of(context).textTheme.headlineSmall),
 const SizedBox(height:12),
 GridView.count(crossAxisCount:3,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisSpacing:8,mainAxisSpacing:8,children:[for(var i=0;i<9;i++)FilledButton.tonal(onPressed:board[i].isEmpty&&winner==null?()=>move(i):null,child:Text(board[i],style:const TextStyle(fontSize:36)))]),
 const SizedBox(height:16),
 FilledButton(onPressed:()=>setState((){board.fillRange(0,9,'');turn='X';}),child:const Text('Новая игра'))
 ])))));
}

class SecurityCenter extends StatefulWidget{
 final ProfileApi api;
 final String uid;
 const SecurityCenter({super.key,required this.api,required this.uid});
 @override State<SecurityCenter> createState()=>_SecurityCenterState();
}
class _SecurityCenterState extends State<SecurityCenter>{
 bool busy=true;
 bool? pin,cloud;
 int? sessions,devices;
 String? error;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  setState(()=>busy=true);
  try{
   final p=await LocalPin(widget.uid).read()!=null;
   final me=await widget.api.request('/auth/me') as Map;
   final ss=await widget.api.request('/sessions') as List;
   final dd=await widget.api.request('/e2ee/devices') as List;
   if(mounted)setState((){pin=p;cloud=me['cloud_password_enabled']==true;sessions=ss.length;devices=dd.where((d)=>d['state']=='active').length;error=null;});
  }catch(_){if(mounted)setState(()=>error='Не удалось проверить параметры безопасности');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Widget status(String title,bool? value)=>ListTile(leading:Icon(value==true?Icons.check_circle_outline:Icons.info_outline),title:Text(title),subtitle:Text(value==null?'Нет данных':value?'Включено':'Выключено'));
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Центр безопасности')),body:ListView(padding:const EdgeInsets.all(16),children:[
 status('Локальный PIN',pin),status('Облачный пароль',cloud),
 ListTile(leading:const Icon(Icons.devices),title:const Text('Активные сеансы'),subtitle:Text(sessions?.toString()??'Нет данных')),
 ListTile(leading:const Icon(Icons.key),title:const Text('Подтверждённые E2EE-устройства'),subtitle:Text(devices?.toString()??'Нет данных')),
 const Text('Проверка показывает текущие настройки, но не гарантирует отсутствие уязвимостей. Проверяйте ключи каждого чата отдельно. Double Ratchet ещё не реализован.'),
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),
 FilledButton(onPressed:busy?null:load,child:const Text('Проверить снова'))
 ]));
}
