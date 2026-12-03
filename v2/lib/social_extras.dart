import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'profile_music.dart';

const statusEmoji=['','😊','😎','🎮','🎧','📚','💻','🌙','🔥','✨','🚀','❤️'];
class ProfileExtras extends StatefulWidget{
 final ProfileApi api;
 const ProfileExtras({super.key,required this.api});
 @override State<ProfileExtras> createState()=>_ProfileExtrasState();
}
class _ProfileExtrasState extends State<ProfileExtras>{
 Map<String,dynamic>? data;
 bool busy=false;
 String? error;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  setState(()=>busy=true);
  try{final result=await widget.api.request('/profile/status');if(mounted)setState((){data=Map<String,dynamic>.from(result as Map);error=null;});}
  catch(_){if(mounted)setState(()=>error='Не удалось загрузить профиль');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> setStatus(String e)async{
  if(busy)return;
  setState(()=>busy=true);
  try{await widget.api.request('/profile/status',method:'PUT',body:{'emoji':e});await load();}
  catch(_){if(mounted)setState(()=>error='Не удалось сохранить статус');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('NEX ID и статус')),body:ListView(padding:const EdgeInsets.all(20),children:[
 if(data!=null)...[
  ListTile(title:const Text('Постоянный NEX ID'),subtitle:SelectableText(data!['nex_id'].toString()),trailing:IconButton(icon:const Icon(Icons.copy),onPressed:()=>Clipboard.setData(ClipboardData(text:data!['nex_id'].toString())))),
  const Text('Эмодзи-статус в профиле'),
  Wrap(spacing:8,runSpacing:8,children:[for(final e in statusEmoji)ChoiceChip(label:Text(e.isEmpty?'Нет':e,style:const TextStyle(fontSize:22)),selected:data!['emoji']==e,onSelected:busy?null:(_)=>setStatus(e))])
 ],
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),TextButton(onPressed:busy?null:load,child:const Text('Обновить'))
 ]));
}
class CloseFriendsScreen extends StatefulWidget{
 final ProfileApi api;
 const CloseFriendsScreen({super.key,required this.api});
 @override State<CloseFriendsScreen> createState()=>_CloseFriendsScreenState();
}
class _CloseFriendsScreenState extends State<CloseFriendsScreen>{
 List<dynamic> people=[];
 Set<String> selected={};
 bool busy=true;
 String? error;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  if(mounted)setState(()=>busy=true);
  try{final rows=await widget.api.request('/stories/close-friends') as List;if(mounted)setState((){people=rows;selected={for(final p in rows)if(p['selected']==true)p['id'].toString()};error=null;});}
  catch(_){if(mounted)setState(()=>error='Список недоступен');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> save()async{
  setState(()=>busy=true);
  try{await widget.api.request('/stories/close-friends',method:'PUT',body:{'ids':selected.toList()});if(mounted)Navigator.pop(context,true);}
  catch(_){if(mounted)setState(()=>error='Не удалось сохранить список');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Близкие друзья')),body:ListView(padding:const EdgeInsets.all(16),children:[
 const Text('Выберите участников существующих чатов. Изменения применяются и к уже опубликованным историям для близких друзей.'),
 for(final p in people)CheckboxListTile(title:Text('@${p['username']}'),value:selected.contains(p['id'].toString()),onChanged:busy?null:(v)=>setState((){final id=p['id'].toString();if(v==true&&selected.length<100){selected.add(id);}else if(v==false){selected.remove(id);}})),
 if(!busy&&people.isEmpty)const Text('Нет доступных контактов'),
 if(error!=null)Text(error!),if(busy)const LinearProgressIndicator(),
 FilledButton(onPressed:busy||error!=null?null:save,child:const Text('Сохранить')),
 TextButton(onPressed:busy?null:load,child:const Text('Обновить'))
 ]));
}
class StoryPollPanel extends StatefulWidget{
 final ProfileApi api;
 final String id;
 final bool own;
 const StoryPollPanel({super.key,required this.api,required this.id,required this.own});
 @override State<StoryPollPanel> createState()=>_StoryPollPanelState();
}
class _StoryPollPanelState extends State<StoryPollPanel>{
 Map<String,dynamic>? poll;
 bool busy=true;
 String? error;
 String get path=>'/stories/${widget.id}';
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  setState(()=>busy=true);
  try{final result=await widget.api.request('$path/poll') as Map;if(mounted)setState((){poll=result['poll'] as Map<String,dynamic>?;error=null;});}
  catch(_){if(mounted)setState(()=>error='Опрос недоступен');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> create()async{
  final q=TextEditingController(),a=TextEditingController(),b=TextEditingController();
  final result=await showDialog<Map<String,dynamic>>(context:context,builder:(c)=>AlertDialog(title:const Text('Создать опрос'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
   TextField(controller:q,maxLength:120,decoration:const InputDecoration(labelText:'Вопрос')),TextField(controller:a,maxLength:80,decoration:const InputDecoration(labelText:'Вариант 1')),TextField(controller:b,maxLength:80,decoration:const InputDecoration(labelText:'Вариант 2'))
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,{'question':q.text.trim(),'options':[a.text.trim(),b.text.trim()]}),child:const Text('Создать'))]));
  q.dispose();a.dispose();b.dispose();
  if(result==null||!mounted)return;
  await submit('$path/poll',result);
 }
 Future<void> submit(String path,Map<String,dynamic> data)async{
  setState(()=>busy=true);
  try{await widget.api.request(path,method:'PUT',body:data);if(mounted)await load();}
  catch(_){if(mounted)setState(()=>error='Не удалось сохранить опрос или голос');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>SafeArea(child:Padding(padding:const EdgeInsets.all(20),child:Column(mainAxisSize:MainAxisSize.min,children:[
 if(poll!=null)...[
 Text(poll!['question'].toString(),style:Theme.of(context).textTheme.titleLarge),
 for(var i=0;i<(poll!['options'] as List).length;i++)ListTile(title:Text(poll!['options'][i].toString()),leading:Icon(poll!['choice']==i?Icons.check_circle:Icons.radio_button_unchecked),trailing:poll!['counts']==null?null:Text(poll!['counts'][i].toString()),onTap:busy||widget.own?null:()=>submit('$path/vote',{'choice':i}))
 ]else if(!busy&&widget.own)FilledButton(onPressed:create,child:const Text('Добавить опрос'))else if(!busy)const Text('В этой истории нет опроса'),
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),
 TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Закрыть'))
 ])));
}
