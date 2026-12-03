import 'package:material_ui/material_ui.dart';
import 'profile_music.dart';

const aiModes={'grammar':'Исправить грамматику','polite':'Убрать нецензурные слова','formal':'Формальный стиль','zen':'Дзен','ancient':'Доисторический стиль','translate':'Перевести'};
const aiLanguages={'ru':'Русский','en':'English','uz':'O‘zbekcha','de':'Deutsch','fr':'Français','es':'Español','tr':'Türkçe','kk':'Қазақша'};
const _replacements={'говно':'экскременты','дерьмо':'экскременты','говна':'экскрементов','говном':'экскрементами','блять':'чёрт','блядь':'чёрт','сука':'негодяй','пиздец':'катастрофа','хуй':'половой орган','хуйню':'ерунду','хуйня':'ерунда','ебать':'вот это да','нахуй':'прочь','мудак':'грубиян','долбоёб':'глупец','долбоеб':'глупец'};
String neutralizeLocal(String value)=>value.replaceAllMapped(RegExp(r'[А-Яа-яЁё]+'),(m){
 final word=m.group(0)!,replacement=_replacements[word.toLowerCase()];
 if(replacement==null)return word;
 if(word==word.toUpperCase())return replacement.toUpperCase();
 if(word[0]==word[0].toUpperCase())return replacement[0].toUpperCase()+replacement.substring(1);
 return replacement;
});

Future<String?> openNexAi(BuildContext context,ProfileApi api,String original,{bool translationOnly=false})=>showModalBottomSheet<String>(context:context,isScrollControlled:true,builder:(_)=>NexAiSheet(api:api,original:original,translationOnly:translationOnly));

class NexAiSheet extends StatefulWidget{
 final ProfileApi api;
 final String original;
 final bool translationOnly;
 const NexAiSheet({super.key,required this.api,required this.original,this.translationOnly=false});
 @override State<NexAiSheet> createState()=>_NexAiSheetState();
}
class _NexAiSheetState extends State<NexAiSheet>{
 late String mode;
 String target='ru';
 bool busy=false,consent=false,online=false,checking=true;
 String? result,error;
 @override void initState(){super.initState();mode=widget.translationOnly?'translate':'grammar';status();}
 Future<void> status()async{
  try{final r=await widget.api.request('/nex-ai/status') as Map;if(mounted)setState(()=>online=r['configured']==true);}
  catch(_){}
  finally{if(mounted)setState(()=>checking=false);}
 }
 Future<void> run()async{
  if(busy||!consent||!online)return;
  setState((){busy=true;error=null;result=null;});
  try{
   final d=await widget.api.request('/nex-ai/rewrite',method:'POST',body:{'text':widget.original,'mode':mode,'target':target,'consent':true}) as Map;
   if(mounted)setState(()=>result=d['text'] as String);
  }catch(_){if(mounted)setState(()=>error='ИИ недоступен или превышен лимит запросов');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>SafeArea(child:SingleChildScrollView(padding:EdgeInsets.fromLTRB(20,20,20,20+MediaQuery.viewInsetsOf(context).bottom),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
 Row(children:[const Icon(Icons.auto_awesome,color:Color(0xff9673ee)),const SizedBox(width:10),Text('NEX AI',style:Theme.of(context).textTheme.titleLarge)]),
 const SizedBox(height:12),const Text('Исходный текст'),SelectableText(widget.original),
 if(!widget.translationOnly)Wrap(spacing:8,children:[for(final e in aiModes.entries)ChoiceChip(label:Text(e.value),selected:mode==e.key,onSelected:busy?null:(_)=>setState((){mode=e.key;result=null;error=null;}))]),
 if(mode=='translate')DropdownButton<String>(value:target,isExpanded:true,items:[for(final e in aiLanguages.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy?null:(v)=>setState((){target=v!;result=null;})),
 if(mode=='polite'&&!widget.translationOnly)OutlinedButton(onPressed:busy?null:()=>setState((){result=neutralizeLocal(widget.original);error=null;}),child:const Text('Локальная замена слов · без интернета')),
 const Text('Онлайн-обработка передаёт только этот выбранный текст серверу NEXCHAT и провайдеру ИИ (OpenAI). Текст перестаёт быть защищённым E2EE на время этой обработки. Не передавайте секреты.'),
 CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('Разрешаю отправить этот текст для обработки'),value:consent,onChanged:busy?null:(v)=>setState(()=>consent=v??false)),
 if(checking)const LinearProgressIndicator()else if(!online)const Text('Онлайн-ИИ ещё не настроен. Локальная замена слов доступна.'),
 FilledButton.icon(onPressed:!busy&&consent&&online?run:null,icon:const Icon(Icons.auto_awesome),label:const Text('Обработать с ИИ')),
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),
 if(result!=null)...[const Divider(),const Text('Результат'),SelectableText(result!),if(!widget.translationOnly)FilledButton(onPressed:busy?null:()=>Navigator.pop(context,result),child:const Text('Вставить в черновик'))],
 TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Закрыть'))
 ])));
}
