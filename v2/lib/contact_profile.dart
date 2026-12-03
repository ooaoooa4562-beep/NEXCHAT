import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'profile_music.dart';
import 'attachments.dart';
import 'stories.dart';
import 'personal_channel.dart';

class ContactProfile extends StatefulWidget {
 final ProfileApi api;
 final String chat;
 final Future<List<Map<String,dynamic>>> Function(String? before) page;
 final Future<void> Function(Map<String,dynamic>) download;
 final VoidCallback? verify;
 const ContactProfile({super.key,required this.api,required this.chat,required this.page,required this.download,this.verify});
 @override State<ContactProfile> createState()=>_ContactProfileState();
}
class _ContactProfileState extends State<ContactProfile>{
 Map<String,dynamic>? data;
 bool busy=false,historyBusy=false,more=true;
 String? error,cursor;
 int tab=0;
 int generation=0;
 List<Map<String,dynamic>> rows=[];
 static const tabs=['Публикации','Медиа','Избранное','Файлы','Ссылки','Музыка'];
 String get path=>'/chats/${widget.chat}';
 String get name{
  final p=data!;
  final n='${p['first_name']??''} ${p['last_name']??''}'.trim();
  final alias=p['alias']?.toString()??'';
  return alias.isNotEmpty?alias:n.isEmpty?p['username'].toString():n;
 }
 @override void initState(){super.initState();reload();}
 Future<void> reload() async{
  if(!mounted)return;
  setState(()=>busy=true);
  try{final p=await widget.api.request('$path/contact');if(mounted)setState((){data=Map<String,dynamic>.from(p as Map);error=null;});}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> perform(Future<void> Function() fn) async{
  if(busy)return;
  setState(()=>busy=true);
  try{await fn();await reload();}
  catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> prefs({String? alias,bool? muted,bool? hideCopy}) async{
  final p=data!;
  await perform(()async{await widget.api.request('$path/contact',method:'PUT',body:{'alias':alias??p['alias'],'muted':muted??p['muted'],'hide_copy':hideCopy??p['hide_copy']});});
 }
 Future<bool> confirm(String title,String body) async=>await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(title),content:Text(body),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Подтвердить'))]))==true;
 Future<void> qr() async{
  await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text('@${data!['username']}'),content:SizedBox(width:240,height:240,child:QrImageView(data:'nexchat://user/${data!['username']}',backgroundColor:Colors.white)),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Закрыть'))]));
 }
 Future<void> action(String a) async{
  final p=data!;
  switch(a){
   case 'share':
    await Clipboard.setData(ClipboardData(text:'@${p['username']}'));
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Имя пользователя скопировано')));
    break;
   case 'qr': await qr();break;
   case 'alias':
    final c=TextEditingController(text:p['alias'].toString());
    final value=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Изменить контакт'),content:TextField(controller:c,maxLength:80,decoration:const InputDecoration(labelText:'Ваше имя для контакта')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(ctx,c.text.trim()),child:const Text('Сохранить'))]));
    c.dispose();if(value!=null&&mounted)await prefs(alias:value);
    break;
   case 'remove':
    if(await confirm('Удалить сохранённое имя?','Это сбросит ваше имя контакта, но не удалит переписку.')&&mounted)await prefs(alias:'');
    break;
   case 'block':
    if(!await confirm(p['blocked']==true?'Разблокировать?':'Заблокировать контакт?','Изменится возможность отправлять новые сообщения.')||!mounted)return;
    await perform(()async{await widget.api.request(p['blocked']==true?'/privacy/blocked/${p['id']}':'/privacy/blocked/${p['username']}',method:p['blocked']==true?'DELETE':'PUT');});
    break;
   case 'timer':
    final seconds=await showDialog<int>(context:context,builder:(c)=>SimpleDialog(title:const Text('Автоудаление новых сообщений'),children:[for(final e in const {0:'Выключено',86400:'24 часа',604800:'7 дней',2592000:'30 дней'}.entries)SimpleDialogOption(onPressed:()=>Navigator.pop(c,e.key),child:Text(e.value))]));
    if(seconds!=null&&mounted&&await confirm('Изменить таймер?','Таймер действует для обоих участников только на новые сообщения. Уже скачанные копии не удаляются.')&&mounted)await perform(()async{await widget.api.request('$path/auto-delete',method:'PUT',body:{'seconds':seconds});});
    break;
   case 'verify': Navigator.pop(context);widget.verify?.call();break;
   case 'copy':
    await prefs(hideCopy:p['hide_copy']!=true);break;
   case 'report':
    final reason=await showDialog<String>(context:context,builder:(c)=>SimpleDialog(title:const Text('Причина жалобы'),children:[for(final e in const {'spam':'Спам','harassment':'Оскорбления или угрозы','other':'Другое'}.entries)SimpleDialogOption(onPressed:()=>Navigator.pop(c,e.key),child:Text(e.value))]));
    if(reason!=null&&mounted&&await confirm('Отправить жалобу?','Передаётся причина и идентификаторы участников, но не текст E2EE-переписки.')&&mounted){
     await perform(()async{await widget.api.request('$path/report',method:'POST',body:{'reason':reason});});
     if(mounted&&error==null)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Жалоба сохранена')));
    }break;
  }
 }
 void chooseTab(int i){setState((){tab=i;rows=[];cursor=null;more=true;historyBusy=false;generation++;});if(i>0&&i<6)loadHistory();}
 Future<void> loadHistory() async{
  if(historyBusy||!more)return;
  final g=generation;
  setState(()=>historyBusy=true);
  try{
   final page=await widget.page(cursor);
   if(!mounted||g!=generation)return;
   setState((){
    rows.addAll(page.where((m)=>m['verified']==true));
    more=page.length==100;
    if(page.isNotEmpty)cursor=page.first['id'].toString();
   });
  }catch(e){if(mounted&&g==generation)setState(()=>error='Не удалось загрузить историю');}
  finally{if(mounted&&g==generation)setState(()=>historyBusy=false);}
 }
 bool media(Map<String,dynamic> m)=>m['file'] is PrivateAttachment&&RegExp(r'\.(jpg|jpeg|png|webp|gif|mp4|mov|webm)$',caseSensitive:false).hasMatch((m['file'] as PrivateAttachment).name);
 bool music(Map<String,dynamic> m)=>m['file'] is PrivateAttachment&&RegExp(r'\.(mp3|wav|m4a|ogg|flac)$',caseSensitive:false).hasMatch((m['file'] as PrivateAttachment).name);
 bool match(Map<String,dynamic> m)=>switch(tab){1=>media(m),2=>m['saved']==true,3=>m['file']!=null,4=>RegExp(r'https?://\S+').hasMatch(m['body'].toString()),5=>music(m),_=>false};
 Widget quick(IconData icon,String label,VoidCallback? onTap)=>Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:FilledButton.tonal(onPressed:onTap,style:FilledButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:14,horizontal:4),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18))),child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(icon,size:25),const SizedBox(height:5),Text(label,style:const TextStyle(fontSize:12))]))));
 PopupMenuItem<String> menu(String id,IconData icon,String title,{bool enabled=true,bool danger=false})=>PopupMenuItem(value:id,enabled:enabled,child:Row(children:[Icon(icon,color:danger?Theme.of(context).colorScheme.error:null),const SizedBox(width:14),Flexible(child:Text(title,style:TextStyle(color:danger?Theme.of(context).colorScheme.error:null)))]));
 @override Widget build(BuildContext context){
  final p=data;
  final theme=Theme.of(context);
  final tracks=p?['tracks'] as List? ?? [];
  return Scaffold(appBar:AppBar(actions:[if(p!=null)PopupMenuButton<String>(onSelected:action,itemBuilder:(_)=>[
   menu('timer',Icons.timer_outlined,'Автоудаление'),menu('share',Icons.share_outlined,'Поделиться контактом'),menu('block',Icons.block,p['blocked']==true?'Разблокировать':'Заблокировать'),menu('alias',Icons.edit_outlined,'Изменить контакт'),menu('remove',Icons.delete_outline,'Удалить сохранённое имя'),menu('gift',Icons.card_giftcard,'Отправить подарок',enabled:false),menu('verify',Icons.lock_outline,'Проверить секретный чат',enabled:widget.verify!=null),menu('copy',Icons.content_copy,p['hide_copy']==true?'Разрешить копирование в профиле':'Скрыть копирование в профиле'),menu('qr',Icons.qr_code,'QR-код контакта'),menu('shortcut',Icons.add_to_home_screen,'Создать ярлык',enabled:false),menu('report',Icons.report_gmailerrorred,'Пожаловаться',danger:true)
  ])]),body:p==null?Center(child:busy?const CircularProgressIndicator():TextButton(onPressed:reload,child:Text(error??'Повторить'))):RefreshIndicator(onRefresh:reload,child:ListView(padding:const EdgeInsets.all(16),children:[
   Center(child:CircleAvatar(radius:58,backgroundImage:p['avatar']==null?null:MemoryImage(base64Decode(p['avatar'] as String)),child:p['avatar']==null?const Icon(Icons.person,size:64):null)),
   const SizedBox(height:20),Text([name,p['emoji_status']??''].where((x)=>x.toString().isNotEmpty).join(' '),textAlign:TextAlign.center,style:theme.textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold),maxLines:2,overflow:TextOverflow.ellipsis),
   Text(p['blocked']==true?'Контакт заблокирован':'@'+p['username'].toString(),textAlign:TextAlign.center,style:theme.textTheme.bodySmall),
   const SizedBox(height:24),
   Row(children:[quick(Icons.chat_bubble,'Чат',()=>Navigator.pop(context)),quick(p['muted']==true?Icons.notifications_off:Icons.notifications,'Звук',busy?null:()=>prefs(muted:p['muted']!=true)),quick(Icons.call,'Звонок',null),quick(Icons.videocam,'Видео',null)]),
   if(tracks.isNotEmpty)Center(child:TextButton.icon(onPressed:()=>showModalBottomSheet(context:context,isScrollControlled:true,builder:(_)=>ProfilePlayer(api:widget.api,tracks:tracks)),icon:const Icon(Icons.music_note),label:Text('${tracks.first['artist']} — ${tracks.first['title']}',maxLines:1,overflow:TextOverflow.ellipsis))),
   const SizedBox(height:16),
   Card(child:Column(children:[
    if(p['birthday_md']!=null)ListTile(leading:const Icon(Icons.cake_outlined),title:Text(p['birthday_md'].toString().split('-').reversed.join('.')),subtitle:const Text('День рождения')),
    if((p['bio']??'').toString().isNotEmpty)ListTile(title:Text(p['bio'].toString()),subtitle:const Text('О себе')),
    ListTile(title:Text('@${p['username']}'),subtitle:const Text('Имя пользователя'),trailing:IconButton(onPressed:qr,icon:const Icon(Icons.qr_code)),onTap:p['hide_copy']==true?null:()=>action('share')),
    if(p['auto_delete_seconds']!=0)ListTile(leading:const Icon(Icons.timer_outlined),title:const Text('Автоудаление включено'),subtitle:Text('${(p['auto_delete_seconds'] as int)~/3600} ч. для новых сообщений'),onTap:()=>action('timer'))
   ])),
   ListTile(leading:const Icon(Icons.campaign_outlined),title:const Text('Личный канал'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>PersonalChannelScreen(api:widget.api,owner:p['id'].toString())))),
   const SizedBox(height:16),
   SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[for(var i=0;i<tabs.length;i++)Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(label:Text(tabs[i]),selected:tab==i,onSelected:(_)=>chooseTab(i)))])),
   if(tab==0)...[const Text('Активные истории'),StoryStrip(key:ValueKey(p['id']),api:StoriesApi(widget.api),owner:p['id'].toString(),composer:false),const Text('Закреплённые истории'),StoryStrip(key:ValueKey('featured-${p['id']}'),api:StoriesApi(widget.api),owner:p['id'].toString(),composer:false,mode:'featured')],
   for(final m in rows.where(match))ListTile(leading:Icon(m['file']!=null?Icons.insert_drive_file:Icons.message_outlined),title:Text(m['body'].toString(),maxLines:2,overflow:TextOverflow.ellipsis),onTap:m['file']!=null?()=>widget.download(m):null),
   if(tab!=0&&rows.where(match).isEmpty&&!historyBusy)const Padding(padding:EdgeInsets.all(16),child:Text('Нет элементов на загруженных страницах')),
   if(tab!=0&&more&&!historyBusy)TextButton(onPressed:loadHistory,child:const Text('Загрузить ещё')),
   if(historyBusy||busy)const LinearProgressIndicator(),if(error!=null)Text(error!,style:TextStyle(color:theme.colorScheme.error))
  ])));
 }
}
