import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'profile_music.dart';

const aiModes={'grammar':'Исправление','polite':'Без мата','formal':'Formal','zen':'Zen','ancient':'Летопись','voice':'Voice','viking':'Viking','corp':'Corp','short':'Short','tribal':'Tribal','biblical':'Biblical','friendly':'Дружелюбно','humor':'Юмор','custom':'Мой стиль','translate':'Перевод','create':'Создать'};
const aiLanguages={'ru':'Русский','en':'English','uz':'O‘zbekcha','de':'Deutsch','fr':'Français','es':'Español','tr':'Türkçe','kk':'Қазақша','sq':'Албанский','ar':'العربية','zh':'中文','ja':'日本語','ko':'한국어','it':'Italiano','pt':'Português','hi':'हिन्दी','uk':'Українська','pl':'Polski','tg':'Тоҷикӣ','ky':'Кыргызча','az':'Azərbaycan','id':'Indonesia','vi':'Tiếng Việt','fa':'فارسی','nl':'Nederlands','sv':'Svenska'};
const _styleIcons={'create':'✨','zen':'🗿','formal':'🤝','voice':'🎙️','viking':'🪓','corp':'💼','short':'🎯','tribal':'🔥','ancient':'📜','biblical':'🕯️','friendly':'😊','humor':'😄','custom':'🎨'};
const _replacements={'говно':'экскременты','дерьмо':'экскременты','говна':'экскрементов','говном':'экскрементами','блять':'чёрт','блядь':'чёрт','сука':'негодяй','пиздец':'катастрофа','хуй':'половой орган','хуйню':'ерунду','хуйня':'ерунда','ебать':'вот это да','нахуй':'прочь','мудак':'грубиян','долбоёб':'глупец','долбоеб':'глупец'};
String neutralizeLocal(String value)=>value.replaceAllMapped(RegExp(r'[А-Яа-яЁё]+'),(m){
 final word=m.group(0)!,replacement=_replacements[word.toLowerCase()];
 if(replacement==null)return word;
 if(word==word.toUpperCase())return replacement.toUpperCase();
 if(word[0]==word[0].toUpperCase())return replacement[0].toUpperCase()+replacement.substring(1);
 return replacement;
});


Future<String?> openNexAi(BuildContext context,ProfileApi api,String original,{bool translationOnly=false})=>showModalBottomSheet<String>(context:context,isScrollControlled:true,useSafeArea:true,builder:(_)=>NexAiSheet(api:api,original:original,translationOnly:translationOnly));

class NexAiButton extends StatelessWidget {
 final VoidCallback? onPressed;
 const NexAiButton({super.key,required this.onPressed});
 @override Widget build(BuildContext context)=>Tooltip(message:'NEX AI',child:InkWell(key:const ValueKey('nex-ai-composer'),borderRadius:BorderRadius.circular(18),onTap:onPressed,child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.auto_awesome,size:19,color:onPressed==null?Theme.of(context).disabledColor:Theme.of(context).colorScheme.primary),Text('AI',style:TextStyle(fontSize:10,fontWeight:FontWeight.w700,color:onPressed==null?Theme.of(context).disabledColor:Theme.of(context).colorScheme.primary))]))));
}

class NexAiSheet extends StatefulWidget{
 final ProfileApi api;
 final String original;
 final bool translationOnly;
 const NexAiSheet({super.key,required this.api,required this.original,this.translationOnly=false});
 @override State<NexAiSheet> createState()=>_NexAiSheetState();
}
class _NexAiSheetState extends State<NexAiSheet>{
 late final TextEditingController source=TextEditingController(text:widget.original);
 final custom=TextEditingController();
 late String mode;
 String target='en';
 bool busy=false,consent=false,online=false,checking=true,emoji=false,expanded=false;
 String? result,error;
 int get tab=>mode=='translate'?0:mode=='grammar'||mode=='polite'?2:1;
 @override void initState(){super.initState();mode=widget.translationOnly?'translate':widget.original.trim().isEmpty?'create':'grammar';status();}
 @override void dispose(){source.dispose();custom.dispose();super.dispose();}
 Future<void> status()async{
  try{final r=await widget.api.request('/nex-ai/status') as Map;if(mounted)setState(()=>online=r['configured']==true);}
  catch(_){}
  finally{if(mounted)setState(()=>checking=false);}
 }
 void select(String value){
  if(busy)return;
  setState((){mode=value;result=null;error=null;});
 }
 void invalidate(){setState((){result=null;error=null;});}
 bool get canRun=>!busy&&source.text.trim().isNotEmpty&&source.text.length<=4000&&(mode=='polite'&&!online||online&&consent)&&(mode!='custom'||custom.text.trim().isNotEmpty);
 Future<void> run()async{
  if(!canRun)return;
  if(mode=='polite'&&!online){
   setState((){result=neutralizeLocal(source.text);error=null;});return;
  }
  setState((){busy=true;error=null;result=null;});
  try{
   final d=await widget.api.request('/nex-ai/rewrite',method:'POST',body:{'text':source.text,'mode':mode,'target':target,'consent':true,'emoji':emoji,'style':mode=='custom'?custom.text.trim():''}) as Map;
   final value=d['text'];
   if(value is! String||value.trim().isEmpty)throw StateError('Empty AI result');
   if(mounted)setState(()=>result=value);
  }catch(e){if(mounted)setState(()=>error=e.toString().contains('429')?'Достигнут лимит NEX AI. Повторите позже.':'Не удалось обработать текст. Проверьте подключение и повторите.');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Widget tabButton(int index,IconData icon,String label){
  final active=tab==index,colors=Theme.of(context).colorScheme;
  return Expanded(child:InkWell(borderRadius:BorderRadius.circular(22),onTap:busy?null:()=>select(index==0?'translate':index==1?'zen':'grammar'),child:AnimatedContainer(duration:const Duration(milliseconds:180),padding:const EdgeInsets.symmetric(vertical:12,horizontal:2),decoration:BoxDecoration(borderRadius:BorderRadius.circular(22),color:active?colors.primaryContainer:Colors.transparent),child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(icon,color:active?colors.onPrimaryContainer:colors.onSurfaceVariant),const SizedBox(height:4),Text(label,style:TextStyle(fontSize:12,fontWeight:FontWeight.w600,color:active?colors.onPrimaryContainer:colors.onSurfaceVariant))]))));
 }
 Widget styleButton(String id,String icon){
  final colors=Theme.of(context).colorScheme,active=mode==id;
  return Padding(padding:const EdgeInsets.only(right:4),child:InkWell(borderRadius:BorderRadius.circular(16),onTap:busy?null:()=>select(id),child:AnimatedContainer(duration:const Duration(milliseconds:180),padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),decoration:BoxDecoration(color:active?colors.primaryContainer:Colors.transparent,borderRadius:BorderRadius.circular(16)),child:Column(mainAxisSize:MainAxisSize.min,children:[Text(icon,style:const TextStyle(fontSize:24)),const SizedBox(height:4),Text(aiModes[id]!,style:TextStyle(fontSize:12,fontWeight:FontWeight.w600,color:active?colors.onPrimaryContainer:colors.onSurface))]))));
 }
 Widget panel(Widget child)=>Container(width:double.infinity,padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(20)),child:child);
 @override Widget build(BuildContext context){
  final colors=Theme.of(context).colorScheme;
  return SafeArea(top:false,child:Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(context).bottom),child:ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.89),child:Column(mainAxisSize:MainAxisSize.min,children:[
   Container(width:36,height:4,margin:const EdgeInsets.only(top:10,bottom:8),decoration:BoxDecoration(color:colors.outlineVariant,borderRadius:BorderRadius.circular(8))),
   Padding(padding:const EdgeInsets.symmetric(horizontal:20),child:Row(children:[Icon(Icons.auto_awesome,color:colors.primary),const SizedBox(width:8),Expanded(child:Text('NEX AI · Редактор',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.bold))),IconButton(tooltip:'Закрыть',onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close))])),
   Flexible(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(16,6,16,14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    if(!widget.translationOnly)Container(padding:const EdgeInsets.all(4),decoration:BoxDecoration(color:colors.surfaceContainerHighest,borderRadius:BorderRadius.circular(26)),child:Row(children:[tabButton(0,Icons.translate,'Перевод'),tabButton(1,Icons.auto_awesome,'Стилизация'),tabButton(2,Icons.spellcheck,'Исправление')])),
    const SizedBox(height:12),
    if(tab==1) ...[SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[for(final e in _styleIcons.entries)styleButton(e.key,e.value)])),const SizedBox(height:8)],
    if(tab==2)Wrap(spacing:8,children:[for(final id in ['grammar','polite'])ChoiceChip(label:Text(aiModes[id]!),selected:mode==id,onSelected:busy?null:(_)=>select(id))]),
    if(mode=='custom')Padding(padding:const EdgeInsets.symmetric(vertical:8),child:TextField(controller:custom,enabled:!busy,maxLength:300,onChanged:(_)=>invalidate(),decoration:const InputDecoration(labelText:'Опиши свой стиль',border:OutlineInputBorder()))),
    panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Row(children:[Expanded(child:Text(mode=='create'?'Что написать?':tab==0?'Исходный язык · автоопределение':'Оригинал',style:const TextStyle(fontWeight:FontWeight.bold))),if(!widget.translationOnly)TextButton(onPressed:busy?null:()=>setState(()=>expanded=!expanded),child:Text(expanded?'Свернуть':'Редактировать'))]),
     if(widget.original.isEmpty||expanded||mode=='create')TextField(controller:source,enabled:!busy&&!widget.translationOnly,maxLength:4000,minLines:2,maxLines:5,onChanged:(_)=>invalidate(),decoration:InputDecoration(hintText:mode=='create'?'Например: поздравь друга с днём рождения':'Введи текст',border:InputBorder.none))else SelectableText(source.text),
     const Divider(height:24),
     if(tab==0)DropdownButtonFormField<String>(initialValue:target,isExpanded:true,decoration:const InputDecoration(labelText:'Перевести на'),items:[for(final e in aiLanguages.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy?null:(v){if(v!=null)setState((){target=v;result=null;error=null;});}),
     Row(children:[const Expanded(child:Text('Результат',style:TextStyle(fontWeight:FontWeight.bold))),if(tab!=2)Row(mainAxisSize:MainAxisSize.min,children:[Checkbox(value:emoji,onChanged:busy?null:(v)=>setState((){emoji=v??false;result=null;})),const Text('Эмодзи')])]),
     if(busy)const Padding(padding:EdgeInsets.symmetric(vertical:12),child:LinearProgressIndicator())else if(result!=null)...[SelectableText(result!),Align(alignment:Alignment.centerRight,child:IconButton(tooltip:'Копировать результат',onPressed:()=>Clipboard.setData(ClipboardData(text:result!)),icon:const Icon(Icons.copy)))]else Text('Здесь появится обработанный текст.',style:TextStyle(color:colors.onSurfaceVariant)),
    ])),
    const SizedBox(height:8),
    if(checking)const LinearProgressIndicator()else if(!online)Text('Облачный NEX AI пока не подключён. Доступна локальная замена нецензурных слов.',style:TextStyle(color:colors.onSurfaceVariant)),
    if(mode=='polite')TextButton.icon(onPressed:busy||source.text.trim().isEmpty?null:()=>setState((){result=neutralizeLocal(source.text);error=null;}),icon:const Icon(Icons.shield_outlined),label:const Text('Обработать локально')),
    if(online)CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('Разрешить облачную обработку'),subtitle:const Text('Только выбранный текст передаётся NEXCHAT и OpenAI вне E2EE. История чата не передаётся.'),value:consent,onChanged:busy?null:(v)=>setState(()=>consent=v??false)),
    if(error!=null)Text(error!,style:TextStyle(color:colors.error)),
    if(result==null&&!busy)SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:canRun?run:null,icon:const Icon(Icons.auto_awesome),label:const Text('Обработать текст'))),
    if(result!=null)SizedBox(width:double.infinity,child:TextButton(onPressed:canRun?run:null,child:const Text('Попробовать ещё раз'))),
   ]))),
   Padding(padding:const EdgeInsets.fromLTRB(16,6,16,16),child:SizedBox(width:double.infinity,child:FilledButton(onPressed:busy||result==null?null:()=>Navigator.pop(context,widget.translationOnly?null:result),child:Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text(widget.translationOnly?'Готово':'Применить'))))),
  ]))));
 }
}
