import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'local_lock.dart';
import 'network_monitor.dart';
import 'chat_preferences.dart';
import 'privacy_settings.dart';
import 'profile_music.dart';
import 'debug_menu.dart';
import 'experimental_settings.dart';
import 'premium.dart';
import 'play_billing.dart';
import 'stories.dart';
import 'social_extras.dart';
import 'nex_extras.dart';
import 'profile_tools.dart';
import 'account_recovery.dart';
import 'personal_channel.dart';

class AccountSettings extends StatefulWidget {
  final Map<String,dynamic> profile;
  final String token, base;
  final NetworkMonitor monitor;
  final ChatPrefs prefs;
  final PlayBilling billing;
  final List<dynamic> chats;
  final VoidCallback toggleTheme;
  final Future<void> Function()? openDevices;
  final bool allowLogout;
  final Future<void> Function() reloadChats,clearChats,addContact;
  const AccountSettings({super.key,required this.monitor,required this.billing,required this.profile,required this.token,required this.base,required this.prefs,required this.chats,required this.toggleTheme,required this.reloadChats,required this.clearChats,required this.addContact,this.openDevices,this.allowLogout=false});
  @override State<AccountSettings> createState()=>_AccountSettingsState();
}
class _AccountSettingsState extends State<AccountSettings> {
  late final TextEditingController first,last,bio,username;
  late Map<String,dynamic> profile;
  String? avatar;
  bool busy=false;
  String? error;
  @override void initState(){
    super.initState();
    profile=Map.of(widget.profile);
    first=TextEditingController(text:profile['first_name']??'');
    last=TextEditingController(text:profile['last_name']??'');
    bio=TextEditingController(text:profile['bio']??'');
    username=TextEditingController(text:profile['username']??'');
    avatar=profile['avatar'] as String?;
    for(final c in [first,last,bio,username]){c.addListener(profileChanged);}
  }
  void profileChanged(){if(mounted)setState((){});}
  bool get dirty=>first.text.trim()!=(profile['first_name']??'')||last.text.trim()!=(profile['last_name']??'')||bio.text.trim()!=(profile['bio']??'')||username.text.trim().replaceFirst(RegExp(r'^@'),'')!=(profile['username']??'')||avatar!=profile['avatar'];
  @override void dispose(){first.dispose();last.dispose();bio.dispose();username.dispose();super.dispose();}
  Future<Map<String,dynamic>> api(String path,{Map<String,dynamic>? body}) async {
    final uri=Uri.parse('${widget.base}$path');
    final headers={'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'};
    final r=await (body==null?http.get(uri,headers:headers):http.put(uri,headers:headers,body:jsonEncode(body))).timeout(const Duration(seconds:45));
    if(r.statusCode!=200)throw Exception(switch(r.statusCode){401=>'Неверный пароль или сессия истекла',409=>'Username уже занят',422=>'Проверьте данные',429=>'Слишком много попыток',_=>'Ошибка сервера'});
    return Map<String,dynamic>.from(jsonDecode(r.body));
  }
  Future<void> pick() async {
    if(busy)return;
    try {
      final file=await ImagePicker().pickImage(source:ImageSource.gallery,maxWidth:512,maxHeight:512,imageQuality:75);
      if(file==null)return;
      if(await file.length()>8*1024*1024)throw Exception('Выберите изображение до 8 МБ');
      final decoded=img.decodeImage(await file.readAsBytes());
      if(decoded==null)throw Exception('Неподдерживаемое изображение');
      final resized=img.copyResize(decoded,width:160,height:160,maintainAspect:true);
      final data=base64Encode(img.encodeJpg(resized,quality:65));
      if(data.length>48000)throw Exception('Слишком большой файл');
      if(mounted)setState(()=>avatar=data);
    }catch(e){if(mounted)setState(()=>error=e.toString());}
  }
  Future<void> save() async {
    if(busy)return;
    setState((){busy=true;error=null;});
    try {
      await api('/profile/me',body:{'first_name':first.text.trim(),'last_name':last.text.trim(),'bio':bio.text.trim(),'username':username.text.trim().replaceFirst(RegExp(r'^@'),''),'avatar':avatar});
      final fresh=await api('/auth/me');
      if(mounted)Navigator.pop(context,fresh);
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> cloud() async {
    final enabled=profile['cloud_password_enabled']==true;
    final p=TextEditingController(), old=TextEditingController(), next=TextEditingController(), confirm=TextEditingController();
    bool remove=false;
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(context)=>StatefulBuilder(builder:(context,setDialog)=>AlertDialog(title:const Text('Облачный пароль'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:p,obscureText:true,decoration:const InputDecoration(labelText:'Пароль аккаунта')),
      if(enabled)TextField(controller:old,obscureText:true,decoration:const InputDecoration(labelText:'Текущий облачный пароль')),
      if(enabled)CheckboxListTile(value:remove,onChanged:(v)=>setDialog(()=>remove=v??false),title:const Text('Отключить облачный пароль')),
      if(!remove)...[TextField(controller:next,obscureText:true,decoration:const InputDecoration(labelText:'Новый пароль (от 12 символов)')),TextField(controller:confirm,obscureText:true,decoration:const InputDecoration(labelText:'Повторите пароль'))]
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),FilledButton(onPressed:(){if(p.text.isEmpty||(!remove&&(next.text.length<12||next.text!=confirm.text)))return;Navigator.pop(context,{'password':p.text,'current_cloud':old.text,'new_cloud':remove?'':next.text});},child:const Text('Сохранить'))])));
    p.dispose();old.dispose();next.dispose();confirm.dispose();
    if(result==null||!mounted)return;
    setState((){busy=true;error=null;});
    try{final r=await api('/auth/cloud-password',body:result);if(mounted)setState(()=>profile['cloud_password_enabled']=r['enabled']);}
    catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> openDebug() async {if(busy)return;await Navigator.push(context,MaterialPageRoute(builder:(_)=>DebugMenu(prefs:widget.prefs,base:widget.base,reloadChats:widget.reloadChats,clearChats:widget.clearChats,addContact:widget.addContact)));if(mounted)setState((){});}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Настройки NEXCHAT'),actions:[DoneAction(blue:!widget.prefs.experimental||widget.prefs.doneBlue,circle:!widget.prefs.experimental||widget.prefs.doneCircle,dirty:dirty,onPressed:busy?null:save)]),body:ListView(padding:const EdgeInsets.all(20),children:[
    Center(child:CircleAvatar(radius:48,backgroundImage:avatar==null?null:MemoryImage(base64Decode(avatar!)),child:avatar==null?const Icon(Icons.person,size:48):null)),
    Center(child:Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text('@${profile['username']??''}',style:Theme.of(context).textTheme.titleLarge))),
    ExpansionTile(leading:const Icon(Icons.edit_outlined),title:const Text('Редактировать профиль'),children:[
    Center(child:TextButton(onPressed:busy?null:pick,child:const Text('Выбрать фотографию'))),
    if(avatar!=null)TextButton(onPressed:busy?null:()=>setState(()=>avatar=null),child:const Text('Удалить фотографию')),
    TextField(controller:first,maxLength:64,decoration:const InputDecoration(labelText:'Имя')),
    TextField(controller:last,maxLength:64,decoration:const InputDecoration(labelText:'Фамилия')),
    TextField(controller:username,maxLength:32,decoration:const InputDecoration(labelText:'Username',prefixText:'@')),
    TextField(controller:bio,maxLength:250,maxLines:3,decoration:const InputDecoration(labelText:'О себе')),
    Padding(padding:const EdgeInsets.all(12),child:FilledButton(onPressed:busy||!dirty?null:save,child:const Text('Сохранить профиль'))),
    ]),
    const Divider(height:24),
    ListTile(leading:const Icon(Icons.brightness_6),title:const Text('Переключить тему'),onTap:widget.toggleTheme),
    SwitchListTile(secondary:const Icon(Icons.battery_saver),title:const Text('Энергосбережение'),value:widget.prefs.saver,onChanged:(value){setState(()=>widget.prefs.saver=value);widget.prefs.save();}),
    if(widget.openDevices!=null)ListTile(leading:const Icon(Icons.devices),title:const Text('Доверенные устройства'),onTap:widget.openDevices),
    if(widget.allowLogout)ListTile(leading:const Icon(Icons.logout),title:const Text('Выйти из аккаунта'),onTap:busy?null:()=>Navigator.pop(context,{'logout':true})),
    const Divider(height:24),
    ListTile(leading:const Icon(Icons.palette_outlined),title:const Text('Настройки чатов'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ChatPreferencesScreen(prefs:widget.prefs,toggleTheme:widget.toggleTheme)))),
    ListTile(leading:const Icon(Icons.folder_outlined),title:const Text('Папки с чатами'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>FolderSettings(prefs:widget.prefs,chats:widget.chats)))),
    ListTile(leading:const Icon(Icons.shield_outlined),title:const Text('Приватность, чёрный список и устройства'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>PrivacySettings(base:widget.base,token:widget.token,prefs:widget.prefs)))),
    ListTile(leading:const Icon(Icons.network_check),title:const Text('Network Monitor'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>NetworkPanel(widget.monitor)))),
    ListTile(leading:const Icon(Icons.badge_outlined),title:const Text('NEX ID и эмодзи-статус'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ProfileExtras(api:ProfileApi(widget.base,widget.token))))),
    ListTile(leading:const Icon(Icons.people_outline),title:const Text('Близкие друзья'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CloseFriendsScreen(api:ProfileApi(widget.base,widget.token))))),
    ListTile(leading:const Icon(Icons.palette_outlined),title:const Text('NEX Studio'),subtitle:const Text('Темы, отдельное оформление чатов и интерфейса'),onTap:()=>widget.prefs.openAppearance(context)),
    ListTile(leading:const Icon(Icons.color_lens_outlined),title:const Text('Импорт и экспорт базовой темы'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>NexStudio(prefs:widget.prefs)))),
    ListTile(leading:const Icon(Icons.sports_esports),title:const Text('NEX Games'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const NexGames()))),
    ListTile(leading:const Icon(Icons.security),title:const Text('Центр безопасности'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>SecurityCenter(api:ProfileApi(widget.base,widget.token),uid:profile['id'].toString())))),
    ListTile(leading:const Icon(Icons.science_outlined),title:const Text('NEX Laboratory'),subtitle:const Text('Меню отладки и экспериментальные функции'),onTap:openDebug),
    ListTile(leading:const Icon(Icons.cake_outlined),title:const Text('День рождения'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>BirthdayScreen(api:ProfileApi(widget.base,widget.token))))),
    ListTile(leading:const Icon(Icons.history),title:const Text('История входов'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>LoginEventsScreen(api:ProfileApi(widget.base,widget.token))))),
    ListTile(leading:const Icon(Icons.archive_outlined),title:const Text('Архив историй'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>Scaffold(appBar:AppBar(title:const Text('Архив историй')),body:StoryStrip(api:StoriesApi(ProfileApi(widget.base,widget.token)),owner:profile['id'].toString(),composer:false,mode:'archive'))))),
    ListTile(leading:const Icon(Icons.campaign_outlined),title:const Text('Мой личный канал'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>PersonalChannelScreen(api:ProfileApi(widget.base,widget.token),owner:profile['id'].toString())))),
    Text('Мои истории',style:Theme.of(context).textTheme.titleLarge),
    StoryStrip(api:StoriesApi(ProfileApi(widget.base,widget.token)),owner:profile['id'].toString()),
    ListTile(leading:const Icon(Icons.workspace_premium,color:Color(0xff9673ee)),title:const Text('NEXUS Premium'),subtitle:Text(widget.prefs.premium?'Активна':r'$0.99 / месяц'),onTap:()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>PremiumScreen(billing:widget.billing,prefs:widget.prefs,base:widget.base,token:widget.token)));if(mounted)setState((){});}),
    ListTile(leading:const Icon(Icons.library_music),title:const Text('Музыка в профиле'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>OwnMusic(api:ProfileApi(widget.base,widget.token))))),
    Text('Конфиденциальность и безопасность',style:Theme.of(context).textTheme.titleLarge),
    ListTile(leading:const Icon(Icons.cloud_outlined),title:const Text('Облачный пароль'),subtitle:Text(profile['cloud_password_enabled']==true?'Включён':'Выключен'),onTap:busy?null:cloud),
    ListTile(leading:const Icon(Icons.pin_outlined),title:const Text('Код-пароль приложения'),subtitle:const Text('Локальная блокировка'),onTap:busy?null:()=>configurePin(context,profile['id'].toString())),
    ListTile(leading:const Icon(Icons.person_remove_outlined),title:const Text('Удалить мой аккаунт'),onTap:busy?null:()async{
      final removed=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>DeleteMyAccount(cloudEnabled:profile['cloud_password_enabled']==true,request:(path,data) async{
        final uri=Uri.parse('${widget.base}$path');
        if(uri.scheme!='https')throw StateError('Требуется HTTPS');
        final r=await http.post(uri,headers:{'Authorization':'Bearer ${widget.token}','Content-Type':'application/json'},body:jsonEncode(data)).timeout(const Duration(seconds:45));
        if(r.statusCode!=200)throw StateError(r.statusCode==401?'Проверьте пароль и облачный пароль':'Удаление не подтверждено сервером');
        return Map<String,dynamic>.from(jsonDecode(r.body) as Map);
      })));
      if(removed==true&&mounted)Navigator.pop(context,{'account_removed':true});
    }),
    if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    if(busy)const LinearProgressIndicator(),
    if(widget.prefs.experimental)Card(child:ListTile(leading:const Icon(Icons.science_outlined),title:const Text('Экспериментальные настройки'),subtitle:const Text('Меню отладки'),onTap:openDebug)),
    VersionFooter(onDebug:openDebug),
  ]));
}
