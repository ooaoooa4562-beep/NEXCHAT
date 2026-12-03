import 'package:material_ui/material_ui.dart';
import 'profile_music.dart';

class BirthdayScreen extends StatefulWidget{
 final ProfileApi api;
 const BirthdayScreen({super.key,required this.api});
 @override State<BirthdayScreen> createState()=>_BirthdayScreenState();
}
class _BirthdayScreenState extends State<BirthdayScreen>{
 int month=1,day=1;
 bool present=false,shared=false,busy=true;
 String? error;
 int get days=>DateTime(2000,month+1,0).day;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  setState(()=>busy=true);
  try{
   final p=await widget.api.request('/profile/birthday') as Map;
   final md=p['month_day'] as String?;
   if(!mounted)return;
   setState((){present=md!=null;shared=p['shared']==true;if(md!=null){month=int.parse(md.substring(0,2));day=int.parse(md.substring(3));}error=null;});
  }catch(_){if(mounted)setState(()=>error='Не удалось загрузить дату');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> save()async{
  setState(()=>busy=true);
  try{await widget.api.request('/profile/birthday',method:'PUT',body:{'month_day':present?'${month.toString().padLeft(2,'0')}-${day.toString().padLeft(2,'0')}':null,'shared':present&&shared});if(mounted)Navigator.pop(context);}
  catch(_){if(mounted)setState(()=>error='Не удалось сохранить дату');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('День рождения')),body:ListView(padding:const EdgeInsets.all(20),children:[
 SwitchListTile(title:const Text('Указать день рождения'),value:present,onChanged:busy?null:(v)=>setState(()=>present=v)),
 if(present)...[
 ListTile(title:const Text('Месяц'),trailing:DropdownButton<int>(value:month,items:[for(var i=1;i<=12;i++)DropdownMenuItem(value:i,child:Text('$i'))],onChanged:busy?null:(v)=>setState((){month=v!;if(day>days)day=days;}))),
 ListTile(title:const Text('День'),trailing:DropdownButton<int>(value:day,items:[for(var i=1;i<=days;i++)DropdownMenuItem(value:i,child:Text('$i'))],onChanged:busy?null:(v)=>setState(()=>day=v!))),
 SwitchListTile(title:const Text('Показывать участникам чатов'),value:shared,onChanged:busy?null:(v)=>setState(()=>shared=v))
 ],
 const Text('Год рождения не хранится. По умолчанию дата скрыта.'),
 if(error!=null)Text(error!),if(busy)const LinearProgressIndicator(),
 FilledButton(onPressed:busy||error!=null?null:save,child:const Text('Сохранить')),TextButton(onPressed:busy?null:load,child:const Text('Обновить'))
 ]));
}
class LoginEventsScreen extends StatefulWidget{
 final ProfileApi api;
 const LoginEventsScreen({super.key,required this.api});
 @override State<LoginEventsScreen> createState()=>_LoginEventsScreenState();
}
class _LoginEventsScreenState extends State<LoginEventsScreen>{
 List<dynamic> rows=[];bool busy=true;String? error;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  setState(()=>busy=true);
  try{final r=await widget.api.request('/auth/login-events') as List;if(mounted)setState((){rows=r;error=null;});}
  catch(_){if(mounted)setState(()=>error='История недоступна');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('История входов')),body:ListView(padding:const EdgeInsets.all(16),children:[
 const Text('Последние 50 успешных входов после обновления. Если не узнаёте устройство, завершите сеанс и измените пароли. Название устройства сообщается клиентом и не доказывает его личность.'),
 for(final r in rows)ListTile(leading:const Icon(Icons.devices),title:Text(r['device_name'].toString()),subtitle:Text(DateTime.tryParse(r['created_at'].toString())?.toLocal().toString()??'')),
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),TextButton(onPressed:busy?null:load,child:const Text('Обновить'))
 ]));
}
class StoryQuestions extends StatefulWidget{
 final ProfileApi api;final String id;final bool own;
 const StoryQuestions({super.key,required this.api,required this.id,required this.own});
 @override State<StoryQuestions> createState()=>_StoryQuestionsState();
}
class _StoryQuestionsState extends State<StoryQuestions>{
 final input=TextEditingController();
 Map<String,dynamic>? data;
 bool busy=true;String? error;
 String get path=>'/stories/${widget.id}';
 @override void initState(){super.initState();load();}
 @override void dispose(){input.dispose();super.dispose();}
 Future<void> load()async{
  setState(()=>busy=true);
  try{final r=Map<String,dynamic>.from(await widget.api.request('$path/question') as Map);if(mounted)setState((){data=r;error=null;if(!widget.own&&(r['answers'] as List).isNotEmpty)input.text=r['answers'][0]['answer'].toString();});}
  catch(_){if(mounted)setState(()=>error='Вопрос недоступен');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> save()async{
  if(input.text.trim().isEmpty)return;
  setState(()=>busy=true);
  try{await widget.api.request('$path/${widget.own?'question':'answer'}',method:'PUT',body:{(widget.own?'prompt':'answer'):input.text.trim()});if(mounted){input.clear();await load();}}
  catch(_){if(mounted)setState(()=>error='Не удалось сохранить');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context){
 final exists=data?['prompt']!=null;
 return SafeArea(child:SingleChildScrollView(padding:EdgeInsets.fromLTRB(20,20,20,20+MediaQuery.viewInsetsOf(context).bottom),child:Column(mainAxisSize:MainAxisSize.min,children:[
 if(exists)Text(data!['prompt'].toString(),style:Theme.of(context).textTheme.titleLarge),
 if(widget.own&&exists)for(final r in data!['answers'] as List)ListTile(title:Text('@${r['username']}'),subtitle:Text(r['answer'].toString())),
 if(data!=null&&(widget.own?!exists:exists))...[
 TextField(controller:input,maxLength:widget.own?120:300,decoration:InputDecoration(labelText:widget.own?'Ваш вопрос':'Ваш ответ')),
 if(!widget.own)const Text('Автор увидит ваше имя и ответ. Это не E2EE-сообщение.'),
 FilledButton(onPressed:busy?null:save,child:Text(widget.own?'Создать вопрос':'Отправить ответ'))
 ],
 if(!exists&&!widget.own&&!busy)const Text('Вопроса нет'),
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Закрыть'))
 ])));
 }
}
