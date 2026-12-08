import 'package:material_ui/material_ui.dart';

/// Local appearance only; does not modify chat data or send settings to the server.
class ChatLook {
 final int? outgoing,incoming,background,gradientEnd,composer;
 final double? radius,fontSize;
 final double spacing,wallpaperOpacity;
 final String font,direction;
 final bool timestamps,showAi,showQuick;
 const ChatLook({this.outgoing,this.incoming,this.background,this.gradientEnd,this.composer,this.radius,this.fontSize,this.spacing=4,this.wallpaperOpacity=1,this.font='system',this.direction='diagonal',this.timestamps=true,this.showAi=true,this.showQuick=true});
 static int? color(dynamic v)=>v is int&&v>=0xff000000&&v<=0xffffffff?v:null;
 static double? number(dynamic v,double min,double max)=>v is num&&v.isFinite?v.toDouble().clamp(min,max).toDouble():null;
 factory ChatLook.fromJson(dynamic raw){
  final m=raw is Map?raw:const {};
  return ChatLook(outgoing:color(m['outgoing']),incoming:color(m['incoming']),background:color(m['background']),gradientEnd:color(m['gradientEnd']),composer:color(m['composer']),radius:number(m['radius'],0,28),fontSize:number(m['fontSize'],12,26),spacing:number(m['spacing'],2,14)??4,wallpaperOpacity:number(m['wallpaperOpacity'],0,1)??1,font:const ['system','monospace','serif'].contains(m['font'])?m['font'] as String:'system',direction:const ['diagonal','horizontal','vertical'].contains(m['direction'])?m['direction'] as String:'diagonal',timestamps:m['timestamps']!=false,showAi:m['showAi']!=false,showQuick:m['showQuick']!=false);
 }
 Map<String,dynamic> toJson()=>{'outgoing':outgoing,'incoming':incoming,'background':background,'gradientEnd':gradientEnd,'composer':composer,'radius':radius,'fontSize':fontSize,'spacing':spacing,'wallpaperOpacity':wallpaperOpacity,'font':font,'direction':direction,'timestamps':timestamps,'showAi':showAi,'showQuick':showQuick};
 ChatLook withValue(String name,dynamic value)=>ChatLook.fromJson({...toJson(),name:value});
 Color bubble(bool own,Color fallback)=>Color((own?outgoing:incoming)??(own?fallback.toARGB32():0xff263747));
 Gradient? gradient(Color fallback,Gradient? legacy){
  if(gradientEnd==null)return outgoing==null?legacy:null;
  final start=bubble(true,fallback);
  final (a,b)=switch(direction){'horizontal'=>(Alignment.centerLeft,Alignment.centerRight),'vertical'=>(Alignment.topCenter,Alignment.bottomCenter),_=>(Alignment.topLeft,Alignment.bottomRight)};
  return LinearGradient(begin:a,end:b,colors:[start,Color(gradientEnd!)]);
 }
 Color textColor(bool own,Color fallback,Gradient? legacy){
  final color=bubble(own,fallback);
  final g=own?gradient(fallback,legacy):null;
  final colors=g is LinearGradient?g.colors:[color];
  double contrast(Color text)=>colors.map((c){final a=c.computeLuminance(),b=text.computeLuminance();return a>b?(a+.05)/(b+.05):(b+.05)/(a+.05);}).reduce((a,b)=>a<b?a:b);
  return contrast(Colors.white)>=contrast(Colors.black)?Colors.white:Colors.black;
 }
 String? get family=>font=='system'?null:font;
 static const presets=<String,ChatLook>{
  'Aurora':ChatLook(outgoing:0xff5a46a4,incoming:0xff29334d,background:0xff141b30,gradientEnd:0xff176b83,composer:0xff26324a,radius:22),
  'Ocean':ChatLook(outgoing:0xff12688e,incoming:0xff233e50,background:0xff102b39,gradientEnd:0xff176d66,composer:0xff234759,radius:20),
  'AMOLED':ChatLook(outgoing:0xff252525,incoming:0xff151515,background:0xff000000,composer:0xff191919,radius:18),
  'Sakura':ChatLook(outgoing:0xffffc6dc,incoming:0xffffe9ef,background:0xfffff5f8,composer:0xffffe8f0,radius:24),
  'Retro':ChatLook(outgoing:0xffcbbd8c,incoming:0xffe7ddbd,background:0xffa69d7f,composer:0xffe7ddbd,radius:6,font:'monospace',spacing:6),
  'Forest':ChatLook(outgoing:0xff285f43,incoming:0xff33493c,background:0xff182a20,composer:0xff304438,radius:18),
  'Midnight':ChatLook(outgoing:0xff344b94,incoming:0xff252e49,background:0xff101628,gradientEnd:0xff623b89,composer:0xff202a43,radius:20),
  'Sunset':ChatLook(outgoing:0xffa34d42,incoming:0xff493444,background:0xff2f202c,gradientEnd:0xff854068,composer:0xff493444,radius:22),
 };
}

class AppearanceEditor extends StatefulWidget{
 final ChatLook initial;
 final Color fallbackAccent,fallbackBackground;
 final Gradient? fallbackGradient;
 final double fallbackRadius,fallbackSize;
 final Future<void> Function(ChatLook?) save;
 final bool perChat;
 const AppearanceEditor({super.key,required this.initial,required this.fallbackAccent,required this.fallbackBackground,this.fallbackGradient,required this.fallbackRadius,required this.fallbackSize,required this.save,this.perChat=false});
 @override State<AppearanceEditor> createState()=>_AppearanceEditorState();
}
class _AppearanceEditorState extends State<AppearanceEditor>{
 late ChatLook look=widget.initial;
 bool busy=false;
 String? error;
 void change(String key,dynamic value)=>setState(()=>look=look.withValue(key,value));
 Future<void> apply(ChatLook? value)async{
  if(busy)return;setState(()=>busy=true);
  try{await widget.save(value);if(mounted)Navigator.pop(context);}
  catch(_){if(mounted)setState(()=>error='Не удалось сохранить оформление');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> choose(String key,String title,int? current)async{
  final controller=TextEditingController(text:((current??0xff279bd8)&0xffffff).toRadixString(16).padLeft(6,'0').toUpperCase());
  final result=await showDialog<int>(context:context,builder:(c)=>StatefulBuilder(builder:(c,refresh){
   final hex=controller.text.trim().replaceFirst('#','');
   final valid=RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex);
   return AlertDialog(title:Text(title),content:Column(mainAxisSize:MainAxisSize.min,children:[
    Wrap(spacing:8,runSpacing:8,children:[for(final n in const [0xff279bd8,0xff7958d9,0xff208060,0xffffb8ce,0xff101010,0xfff8f8f8,0xffe69738,0xffb34568,0xff263747,0xff15212c])InkWell(onTap:()=>refresh(()=>controller.text=(n&0xffffff).toRadixString(16).padLeft(6,'0')),child:CircleAvatar(backgroundColor:Color(n)))]),
    TextField(controller:controller,maxLength:7,onChanged:(_)=>refresh((){}),decoration:const InputDecoration(prefixText:'#',labelText:'HEX')),
   ]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:valid?()=>Navigator.pop(c,0xff000000|int.parse(hex,radix:16)):null,child:const Text('Выбрать'))]);
  }));
  controller.dispose();if(mounted&&result!=null)change(key,result);
 }
 Widget colorTile(String key,String title,int? value,Color fallback)=>ListTile(title:Text(title),leading:CircleAvatar(backgroundColor:value==null?fallback:Color(value)),trailing:value==null?const Icon(Icons.chevron_right):IconButton(tooltip:'Сбросить',onPressed:()=>change(key,null),icon:const Icon(Icons.restart_alt)),onTap:()=>choose(key,title,value??fallback.toARGB32()));
 Widget sample(String value,bool own)=>Align(alignment:own?Alignment.centerRight:Alignment.centerLeft,child:Container(margin:EdgeInsets.all(look.spacing),padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:look.bubble(own,widget.fallbackAccent),gradient:own?look.gradient(widget.fallbackAccent,widget.fallbackGradient):null,borderRadius:BorderRadius.circular(look.radius??widget.fallbackRadius)),child:Column(crossAxisAlignment:CrossAxisAlignment.end,mainAxisSize:MainAxisSize.min,children:[Text(value,style:TextStyle(fontSize:look.fontSize??widget.fallbackSize,fontFamily:look.family,color:look.textColor(own,widget.fallbackAccent,widget.fallbackGradient))),if(look.timestamps)Text('22:10',style:TextStyle(fontSize:11,color:look.textColor(own,widget.fallbackAccent,widget.fallbackGradient)))])));
 @override Widget build(BuildContext context){
  final colors=Theme.of(context).colorScheme;
  return Scaffold(appBar:AppBar(title:Text(widget.perChat?'Оформление этого чата':'NEX Studio · Оформление')),body:ListView(padding:const EdgeInsets.all(16),children:[
   Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:look.background==null?widget.fallbackBackground:Color(look.background!),borderRadius:BorderRadius.circular(20)),child:Column(children:[sample('Привет! Как дела?',false),sample('Отлично! ✨',true),Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:look.composer==null?colors.surfaceContainerHighest:Color(look.composer!),borderRadius:BorderRadius.circular(24)),child:Row(children:[if(look.showAi)const Icon(Icons.auto_awesome),const SizedBox(width:8),const Expanded(child:Text('Сообщение')),if(look.showQuick)const Icon(Icons.quickreply_outlined),const Icon(Icons.send)]))])),
   const SizedBox(height:16),const Text('Готовые темы'),
   Wrap(spacing:8,runSpacing:4,children:[for(final e in ChatLook.presets.entries)ActionChip(avatar:CircleAvatar(backgroundColor:Color(e.value.outgoing!)),label:Text(e.key),onPressed:()=>setState(()=>look=e.value))]),
   const Divider(),
   colorTile('outgoing','Исходящие сообщения',look.outgoing,widget.fallbackAccent),
   colorTile('incoming','Входящие сообщения',look.incoming,const Color(0xff263747)),
   colorTile('background','Цвет фона',look.background,widget.fallbackBackground),
   colorTile('composer','Панель ввода',look.composer,colors.surfaceContainerHighest),
   SwitchListTile(title:const Text('Градиент сообщений'),value:look.gradientEnd!=null,onChanged:(v)=>change('gradientEnd',v?0xff6c55bb:null)),
   if(look.gradientEnd!=null)...[colorTile('gradientEnd','Второй цвет',look.gradientEnd,const Color(0xff6c55bb)),ListTile(title:const Text('Направление градиента'),trailing:DropdownButton<String>(value:look.direction,items:const [DropdownMenuItem(value:'diagonal',child:Text('По диагонали')),DropdownMenuItem(value:'horizontal',child:Text('Горизонтально')),DropdownMenuItem(value:'vertical',child:Text('Вертикально'))],onChanged:(v)=>change('direction',v)))],
   const Divider(),Text('Размер шрифта · ${(look.fontSize??widget.fallbackSize).round()}'),Slider(min:12,max:26,divisions:14,value:(look.fontSize??widget.fallbackSize).clamp(12,26).toDouble(),onChanged:(v)=>change('fontSize',v)),
   ListTile(title:const Text('Шрифт'),trailing:DropdownButton<String>(value:look.font,items:const [DropdownMenuItem(value:'system',child:Text('Системный')),DropdownMenuItem(value:'monospace',child:Text('Моноширинный')),DropdownMenuItem(value:'serif',child:Text('С засечками'))],onChanged:(v)=>change('font',v))),
   Text('Скругление · ${(look.radius??widget.fallbackRadius).round()}'),Slider(min:0,max:28,divisions:28,value:(look.radius??widget.fallbackRadius).clamp(0,28).toDouble(),onChanged:(v)=>change('radius',v)),
   Text('Расстояние между сообщениями · ${look.spacing.round()}'),Slider(min:2,max:14,divisions:12,value:look.spacing,onChanged:(v)=>change('spacing',v)),
   Text('Яркость фотообоев · ${(look.wallpaperOpacity*100).round()}%'),Slider(min:0,max:1,divisions:20,value:look.wallpaperOpacity,onChanged:(v)=>change('wallpaperOpacity',v)),
   SwitchListTile(title:const Text('Время на сообщениях'),value:look.timestamps,onChanged:(v)=>change('timestamps',v)),
   SwitchListTile(title:const Text('Кнопка NEX AI'),value:look.showAi,onChanged:(v)=>change('showAi',v)),
   SwitchListTile(title:const Text('Кнопка быстрых ответов'),value:look.showQuick,onChanged:(v)=>change('showQuick',v)),
   if(error!=null)Text(error!,style:TextStyle(color:colors.error)),
   FilledButton(onPressed:busy?null:()=>apply(look),child:const Text('Применить оформление')),
   TextButton(onPressed:busy?null:()=>apply(null),child:Text(widget.perChat?'Использовать общую тему':'Сбросить оформление')),
   const Text('Настройки действуют только на этом устройстве. Они не меняют содержимое сообщений.'),
  ]));
 }
}
