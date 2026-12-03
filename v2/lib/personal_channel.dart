import 'package:material_ui/material_ui.dart';
import 'profile_music.dart';
import 'social_extras.dart';

class PersonalChannelScreen extends StatefulWidget{
 final ProfileApi api;
 final String owner;
 const PersonalChannelScreen({super.key,required this.api,required this.owner});
 @override State<PersonalChannelScreen> createState()=>_PersonalChannelScreenState();
}
class _PersonalChannelScreenState extends State<PersonalChannelScreen>{
 Map<String,dynamic>? channel;
 List<dynamic> posts=[];
 bool own=false,busy=true;
 String? error;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  if(!mounted)return;setState(()=>busy=true);
  try{final d=await widget.api.request('/profile/channel/${widget.owner}') as Map;if(mounted)setState((){channel=d['channel'] as Map<String,dynamic>?;posts=d['posts'] as List;own=d['own']==true;error=null;});}
  catch(_){if(mounted)setState(()=>error='Канал недоступен');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> action(String path,String method,[Map<String,dynamic>? body])async{
  if(busy)return;setState(()=>busy=true);
  try{await widget.api.request(path,method:method,body:body);await load();}
  catch(_){if(mounted)setState(()=>error='Не удалось выполнить действие');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> edit()async{
  final title=TextEditingController(text:channel?['title']?.toString()??''),description=TextEditingController(text:channel?['description']?.toString()??'');
  var audience=channel?['audience']?.toString()??'self';
  final d=await showDialog<Map<String,dynamic>>(context:context,builder:(c)=>StatefulBuilder(builder:(c,update)=>AlertDialog(title:const Text('Личный канал'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
   TextField(controller:title,maxLength:80,decoration:const InputDecoration(labelText:'Название')),
   TextField(controller:description,maxLength:250,maxLines:3,decoration:const InputDecoration(labelText:'Описание')),
   DropdownButton<String>(value:audience,isExpanded:true,items:const [DropdownMenuItem(value:'self',child:Text('Только я')),DropdownMenuItem(value:'chats',child:Text('Участники моих чатов')),DropdownMenuItem(value:'close',child:Text('Близкие друзья'))],onChanged:(v)=>update(()=>audience=v!)),
   const Text('Посты не являются сквозно зашифрованными сообщениями. Изменение аудитории применяется ко всем постам.')
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,{'title':title.text.trim(),'description':description.text.trim(),'audience':audience}),child:const Text('Сохранить'))])));
  title.dispose();description.dispose();
  if(d!=null&&mounted)await action('/profile/channel','PUT',d);
 }
 Future<void> publish()async{
  final c=TextEditingController();
  final value=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Новая публикация'),content:TextField(controller:c,maxLength:2000,maxLines:6),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(ctx,c.text.trim()),child:const Text('Опубликовать'))]));
  c.dispose();if(value!=null&&value.isNotEmpty&&mounted)await action('/profile/channel/posts','POST',{'body':value});
 }
 Future<void> remove(String path,String title)async{
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(title),content:const Text('Действие необратимо.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))]));
  if(yes==true&&mounted)await action(path,'DELETE');
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Личный канал'),actions:[if(own)IconButton(onPressed:busy?null:edit,icon:const Icon(Icons.edit_outlined))]),body:RefreshIndicator(onRefresh:load,child:ListView(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(16),children:[
 if(channel!=null)...[
  const Icon(Icons.campaign_outlined,size:64),
  Center(child:Text(channel!['title'].toString(),style:Theme.of(context).textTheme.headlineSmall)),
  Center(child:Text(channel!['description'].toString())),
  if(own)...[
   Text('Аудитория: ${const {'self':'Только я','chats':'Участники чатов','close':'Близкие друзья'}[channel!['audience']]}'),
   if(channel!['audience']=='close')TextButton(onPressed:busy?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CloseFriendsScreen(api:widget.api))),child:const Text('Управлять близкими друзьями')),
   FilledButton.icon(onPressed:busy||posts.length>=100?null:publish,icon:const Icon(Icons.add),label:const Text('Новая публикация'))
  ],
  for(final p in posts)Card(child:ListTile(title:Text(p['body'].toString()),subtitle:Text(DateTime.tryParse(p['created_at'].toString())?.toLocal().toString()??''),trailing:own?IconButton(onPressed:busy?null:()=>remove('/profile/channel/posts/${p['id']}','Удалить публикацию?'),icon:const Icon(Icons.delete_outline)):null)),
  if(posts.isEmpty)const Text('Публикаций пока нет'),
  if(own)TextButton(onPressed:busy?null:()=>remove('/profile/channel','Удалить канал и все публикации?'),child:const Text('Удалить канал'))
 ]else if(!busy&&error==null)...[const Text('Канал не создан или недоступен'),if(own)FilledButton(onPressed:edit,child:const Text('Создать личный канал'))],
 if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),TextButton(onPressed:busy?null:load,child:const Text('Обновить'))
 ])));
}
