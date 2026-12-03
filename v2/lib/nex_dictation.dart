import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const speechLanguages={'ru-RU':'Русский','en-US':'English','uz-UZ':'O‘zbekcha','kk-KZ':'Қазақша','tr-TR':'Türkçe','de-DE':'Deutsch','fr-FR':'Français','es-ES':'Español'};
const _speechChannel=MethodChannel('nexchat/speech');

/// Insert at the selection without losing any existing draft.
TextEditingValue insertDictation(TextEditingValue draft,String words){
 final text=draft.text,selection=draft.selection;
 final start=selection.isValid&&selection.start<=text.length?selection.start:text.length;
 final end=selection.isValid&&selection.end<=text.length?selection.end:text.length;
 final spoken=words.trim();
 if(spoken.isEmpty)return draft;
 final before=text.substring(0,start),after=text.substring(end);
 final leading=before.isNotEmpty&&!RegExp(r'\s$').hasMatch(before)?' ':'';
 final trailing=after.isNotEmpty&&!RegExp(r'^[\s,.!?;:]').hasMatch(after)?' ':'';
 final insert='$leading$spoken$trailing';
 return TextEditingValue(text:'$before$insert$after',selection:TextSelection.collapsed(offset:start+insert.length));
}

class NexDictationButton extends StatelessWidget{
 final VoidCallback? onPressed;
 final bool busy;
 final Color? color;
 const NexDictationButton({super.key,required this.onPressed,this.busy=false,this.color});
 @override Widget build(BuildContext context)=>IconButton(tooltip:'Диктовка · речь в текст',onPressed:busy?null:onPressed,icon:busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):Icon(Icons.mic_none_rounded,color:onPressed==null?null:color));
}

Future<String?> openDictation(BuildContext context)async{
 if(!Platform.isAndroid)return null;
 return showModalBottomSheet<String>(context:context,isScrollControlled:true,useSafeArea:true,builder:(_)=>const _DictationSheet());
}
class _DictationSheet extends StatefulWidget{
 const _DictationSheet();
 @override State<_DictationSheet> createState()=>_DictationSheetState();
}
class _DictationSheetState extends State<_DictationSheet>{
 String language='ru-RU';
 bool busy=false;
 String? error;
 final result=TextEditingController();
 List<String> alternatives=[];
 @override void dispose(){result.dispose();super.dispose();}
 Future<void> recognize()async{
  if(busy)return;
  setState((){busy=true;error=null;});
  try{
   final words=await _speechChannel.invokeListMethod<String>('recognize',{'language':language});
   if(!mounted)return;
   if(words!=null&&words.isNotEmpty){setState((){alternatives=words;result.text=words.first;});}
   else{setState(()=>error='Речь не распознана или запись отменена. Можно повторить.');}
  }on PlatformException catch(e){
   if(mounted)setState(()=>error=switch(e.code){
    'UNAVAILABLE'=>'На устройстве нет службы распознавания речи. Установите или включите системное голосовое распознавание.',
    'PERMISSION'=>'Разрешите микрофон в настройках распознавания речи.',
    _=>'Не удалось распознать речь. Проверьте микрофон, язык и подключение.'});
  }catch(_){if(mounted)setState(()=>error='Распознавание речи недоступно.');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>SafeArea(top:false,child:SingleChildScrollView(padding:EdgeInsets.fromLTRB(20,20,20,20+MediaQuery.viewInsetsOf(context).bottom),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  Row(children:[Icon(Icons.mic_none_rounded,color:Theme.of(context).colorScheme.primary,size:32),const SizedBox(width:8),Expanded(child:Text('NEX AI · Диктовка',style:Theme.of(context).textTheme.titleLarge)),IconButton(onPressed:busy?null:()=>Navigator.pop(context),icon:const Icon(Icons.close))]),
  const SizedBox(height:12),
  DropdownButtonFormField<String>(initialValue:language,isExpanded:true,decoration:const InputDecoration(labelText:'Язык речи',border:OutlineInputBorder()),items:[for(final e in speechLanguages.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy?null:(v){if(v!=null)setState(()=>language=v);}),
  const SizedBox(height:12),
  const Text('Распознавание выполняет системная служба Android. Она может передавать звук своему провайдеру через интернет. NEXCHAT не отправляет звук на свой сервер. Доступность языков зависит от устройства.'),
  const SizedBox(height:12),
  FilledButton.icon(onPressed:busy?null:recognize,icon:const Icon(Icons.mic),label:Text(busy?'Распознавание…':'Начать диктовку')),
  if(busy)const LinearProgressIndicator(),
  if(error!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
  if(alternatives.length>1)Wrap(spacing:8,children:[for(final a in alternatives)ActionChip(label:Text(a,maxLines:1,overflow:TextOverflow.ellipsis),onPressed:busy?null:()=>setState(()=>result.text=a))]),
  TextField(controller:result,enabled:!busy,minLines:2,maxLines:5,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Распознанный текст',hintText:'Здесь появится текст',border:OutlineInputBorder())),
  const SizedBox(height:12),
  FilledButton.tonal(onPressed:busy||result.text.trim().isEmpty?null:()=>Navigator.pop(context,result.text.trim()),child:const Text('Вставить в сообщение')),
 ]))));
}
bool dictationFits(TextEditingValue value,int maxBytes)=>utf8.encode(value.text).length<=maxBytes;
