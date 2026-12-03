import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'secure_store.dart';
import 'chat_appearance.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;

class ChatPrefs extends ChangeNotifier {
  ChatPrefs(this.uid);
  final String uid;
  static const store=SecureStore();
  double size=16,radius=16;
  int color=0,wall=0;
  int? customAccent,customBackground,gradientEnd;
  bool useGradient=false;
  ChatLook appearance=const ChatLook();
  Map<String,ChatLook> chatLooks={};
  ChatLook lookFor(String? id)=>id==null?appearance:chatLooks[id]??appearance;
  Future<void> changeLook(String? id,ChatLook? value) async {
    if(id==null){appearance=value??const ChatLook();}
    else if(value==null){chatLooks.remove(id);}
    else{if(chatLooks.length>=200&&!chatLooks.containsKey(id))throw StateError('Too many custom chats');chatLooks[id]=value;}
    await save();
  }
  bool three=false,saver=false;
  bool compact=false,bold=false,frameMetrics=false,diagnosticLogging=false,experimental=false;
  bool cameraCapture=false;
  DateTime? premiumUntil;
  bool get premium=>premiumUntil?.isAfter(DateTime.now().toUtc())??false;
  int get textLimit=>premium?5600:2800;
  bool autoReply=false;
  String autoReplyText='Сейчас не могу ответить. Напишу позже!';
  void updatePremium(DateTime? until){if(premiumUntil==until)return;premiumUntil=until;notifyListeners();}
  bool doneBlue=true,doneCircle=true,newVoice=true,voiceNoise=false;
  int videoResolution=480,cameraResolution=720,videoFps=30,videoBitrate=1200000;
  int get captureResolution=>videoResolution<cameraResolution?videoResolution:cameraResolution;
  int get captureFps=>experimental?videoFps:30;
  int get captureBitrate=>experimental?videoBitrate:1200000;
  int get captureHeight=>experimental?captureResolution:480;
  final List<String> diagnosticEvents=[];
  void recordDiagnostic(String code){
    if(!diagnosticLogging||!const {'chats.ok','chats.error','config.ok','config.error','cache.clear','camera.test'}.contains(code))return;
    diagnosticEvents.add('${DateTime.now().toUtc().toIso8601String()} $code');
    if(diagnosticEvents.length>100)diagnosticEvents.removeAt(0);
  }
  String swipe='pin';
  String? wallpaper;
  Map<String,List<String>> folders={};
  Set<String> pinned={},archived={};
  static const colors=[0xff279bd8,0xff8b5cf6,0xff16a085,0xffe67e22,0xffd94679];
  static const backgrounds=[0xff15212c,0xff243b43,0xff352943,0xff202020];
  String get key=>'nexchat.preferences.$uid';
  Future<void> load() async {
    final raw=await store.read(key:key);
    if(raw==null)return;
    final m=jsonDecode(raw) as Map;
    size=(m['size'] as num? ??16).toDouble().clamp(12,26).toDouble();
    radius=(m['radius'] as num? ??16).toDouble().clamp(0,24).toDouble();
    color=(m['color'] as int? ??0).clamp(0,colors.length-1).toInt();
    wall=(m['wall'] as int? ??0).clamp(0,backgrounds.length-1).toInt();
    customAccent=m['customAccent'] is int?m['customAccent'] as int:null;
    customBackground=m['customBackground'] is int?m['customBackground'] as int:null;
    gradientEnd=m['gradientEnd'] is int?m['gradientEnd'] as int:null;
    useGradient=m['useGradient']==true;
    appearance=ChatLook.fromJson(m['appearance']);
    final looks=m['chatLooks'];
    if(looks is Map){chatLooks={for(final e in looks.entries.take(200))if(e.key is String)e.key as String:ChatLook.fromJson(e.value)};}
    three=m['three']==true;saver=m['saver']==true;
    compact=m['compact']==true;bold=m['bold']==true;frameMetrics=m['frameMetrics']==true;
    diagnosticLogging=m['diagnosticLogging']==true;experimental=m['experimental']==true;cameraCapture=m['cameraCapture']==true;
    doneBlue=m['doneBlue']!=false;doneCircle=m['doneCircle']!=false;newVoice=m['newVoice']!=false;voiceNoise=m['voiceNoise']==true;
    videoResolution=const [480,720,1080].contains(m['videoResolution'])?m['videoResolution'] as int:480;
    cameraResolution=const [480,720,1080].contains(m['cameraResolution'])?m['cameraResolution'] as int:720;
    videoFps=m['videoFps']==60?60:30;
    videoBitrate=const [600000,1200000,2000000,4000000].contains(m['videoBitrate'])?m['videoBitrate'] as int:1200000;
    autoReply=m['autoReply']==true;autoReplyText=m['autoReplyText'] is String?m['autoReplyText'] as String:'Сейчас не могу ответить. Напишу позже!';
    swipe=m['swipe'] as String? ??'pin';wallpaper=m['wallpaper'] as String?;
    folders=(m['folders'] as Map? ??{}).map((k,v)=>MapEntry(k.toString(),List<String>.from(v as List)));
    pinned=Set<String>.from(m['pinned']??[]);archived=Set<String>.from(m['archived']??[]);
    notifyListeners();
  }
  Future<void> save() async {
    notifyListeners();
    await store.write(key:key,value:jsonEncode({'size':size,'radius':radius,'color':color,'wall':wall,'customAccent':customAccent,'customBackground':customBackground,'gradientEnd':gradientEnd,'useGradient':useGradient,'appearance':appearance.toJson(),'chatLooks':chatLooks.map((k,v)=>MapEntry(k,v.toJson())),'three':three,'saver':saver,'compact':compact,'bold':bold,'frameMetrics':frameMetrics,'diagnosticLogging':diagnosticLogging,'experimental':experimental,'cameraCapture':cameraCapture,'autoReply':autoReply,'autoReplyText':autoReplyText,'doneBlue':doneBlue,'doneCircle':doneCircle,'newVoice':newVoice,'voiceNoise':voiceNoise,'videoResolution':videoResolution,'cameraResolution':cameraResolution,'videoFps':videoFps,'videoBitrate':videoBitrate,'swipe':swipe,'wallpaper':wallpaper,'folders':folders,'pinned':pinned.toList(),'archived':archived.toList()}));
  }
  Color get accent=>Color(customAccent??colors[color]);
  Gradient? get bubbleGradient=>useGradient&&gradientEnd!=null?LinearGradient(colors:[accent,Color(gradientEnd!)]):null;
  BoxDecoration background([String? id]){final look=lookFor(id);return BoxDecoration(color:Color(look.background??customBackground??backgrounds[wall]),image:wallpaper==null?null:DecorationImage(image:MemoryImage(base64Decode(wallpaper!)),fit:BoxFit.cover,opacity:look.wallpaperOpacity));}
  Future<void> openAppearance(BuildContext context,[String? id])=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>AppearanceEditor(initial:lookFor(id),fallbackAccent:accent,fallbackBackground:Color(customBackground??backgrounds[wall]),fallbackGradient:bubbleGradient,fallbackRadius:radius,fallbackSize:size,save:(value)=>changeLook(id,value),perChat:id!=null)));
  void applySwipe(String id){
    final set=swipe=='archive'?archived:pinned;
    if(!set.add(id))set.remove(id);
    save();
  }
}

class ChatPreferencesScreen extends StatefulWidget {
  final ChatPrefs prefs;
  final VoidCallback toggleTheme;
  const ChatPreferencesScreen({super.key,required this.prefs,required this.toggleTheme});
  @override State<ChatPreferencesScreen> createState()=>_ChatPreferencesScreenState();
}
class _ChatPreferencesScreenState extends State<ChatPreferencesScreen>{
  ChatPrefs get p=>widget.prefs;
  void change(VoidCallback action){setState(action);p.save();}
  Future<void> pick() async {
    try{
      final f=await ImagePicker().pickImage(source:ImageSource.gallery,maxWidth:640,maxHeight:640,imageQuality:65);
      if(f==null||!mounted)return;
      if(await f.length()>4*1024*1024)throw Exception();
      final decoded=img.decodeImage(await f.readAsBytes());
      if(decoded==null)throw Exception();
      final resized=img.copyResize(decoded,width:360);
      if(mounted)change(()=>p.wallpaper=base64Encode(img.encodeJpg(resized,quality:55)));
    }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось открыть изображение')));}
  }
  Widget bubble(String s,bool own)=>Align(alignment:own?Alignment.centerRight:Alignment.centerLeft,child:Container(margin:const EdgeInsets.all(6),padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:own?p.accent:const Color(0xff263747),borderRadius:BorderRadius.circular(p.radius)),child:Text(s,style:TextStyle(color:Colors.white,fontSize:p.size))));
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Настройки чатов')),body:ListView(padding:const EdgeInsets.all(16),children:[
    ListTile(leading:const Icon(Icons.tune),title:const Text('Расширенное оформление'),subtitle:const Text('8 тем, цвета, шрифты и панель ввода'),onTap:() async {await p.openAppearance(context);if(mounted)setState((){});}),
    const Text('Размер текста сообщений'),Slider(value:p.size,min:12,max:26,divisions:14,label:p.size.round().toString(),onChanged:(v)=>change(()=>p.size=v)),
    Container(decoration:p.background(),padding:const EdgeInsets.all(12),child:Column(children:[bubble('Доброе утро! 👋',false),bubble('Привет! 😎',true)])),
    ListTile(leading:const Icon(Icons.wallpaper),title:const Text('Изменить обои'),onTap:pick),
    Wrap(spacing:10,children:[for(var i=0;i<ChatPrefs.backgrounds.length;i++)ChoiceChip(label:CircleAvatar(backgroundColor:Color(ChatPrefs.backgrounds[i])),selected:p.wall==i&&p.wallpaper==null,onSelected:(_)=>change((){p.wall=i;p.wallpaper=null;p.customBackground=null;}))]),
    const SizedBox(height:16),const Text('Цветовая тема сообщений'),
    Wrap(spacing:10,children:[for(var i=0;i<ChatPrefs.colors.length;i++)ChoiceChip(label:CircleAvatar(backgroundColor:Color(ChatPrefs.colors[i])),selected:p.color==i,onSelected:(_)=>change((){p.color=i;p.customAccent=null;p.useGradient=false;}))]),
    ListTile(leading:const Icon(Icons.brightness_6),title:const Text('Переключить дневную / ночную тему'),onTap:widget.toggleTheme),
    const Divider(),const Text('Углы блоков с сообщениями'),Slider(value:p.radius,min:0,max:24,divisions:24,label:p.radius.round().toString(),onChanged:(v)=>change(()=>p.radius=v)),
    SwitchListTile(title:const Text('Трёхстрочный список чатов'),value:p.three,onChanged:(v)=>change(()=>p.three=v)),
    ListTile(title:const Text('Смахивание влево'),trailing:DropdownButton<String>(value:p.swipe,items:const [DropdownMenuItem(value:'pin',child:Text('Закрепить')),DropdownMenuItem(value:'archive',child:Text('Архивировать'))],onChanged:(v)=>change(()=>p.swipe=v!))),
    const Divider(),const Text('Энергосбережение'),SwitchListTile(title:const Text('Снизить частоту фоновых обновлений'),subtitle:const Text('Обновление списка чатов раз в 30 секунд вместо 10'),value:p.saver,onChanged:(v)=>change(()=>p.saver=v)),
  ]));
}

class FolderSettings extends StatefulWidget {
  final ChatPrefs prefs;
  final List<dynamic> chats;
  const FolderSettings({super.key,required this.prefs,required this.chats});
  @override State<FolderSettings> createState()=>_FolderSettingsState();
}
class _FolderSettingsState extends State<FolderSettings>{
  Future<void> edit([String? existing]) async{
    final c=TextEditingController(text:existing??'');
    final ids=<String>{...?widget.prefs.folders[existing]};
    final result=await showDialog<String>(context:context,builder:(context)=>StatefulBuilder(builder:(context,update)=>AlertDialog(title:const Text('Папка с чатами'),content:SizedBox(width:400,child:SingleChildScrollView(child:Column(children:[TextField(controller:c,maxLength:24,decoration:const InputDecoration(labelText:'Название')),for(final chat in widget.chats)CheckboxListTile(value:ids.contains(chat['id'].toString()),title:Text(chat['title'].toString()),onChanged:(v)=>update((){if(v==true){ids.add(chat['id'].toString());}else{ids.remove(chat['id'].toString());}}))]))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(context,c.text.trim()),child:const Text('Сохранить'))])));
    c.dispose();if(!mounted||result==null||result.isEmpty)return;
    if(result=='Все чаты'||result=='Архив'||(result!=existing&&widget.prefs.folders.containsKey(result)))return;
    setState((){if(existing!=null)widget.prefs.folders.remove(existing);widget.prefs.folders[result]=ids.toList();});await widget.prefs.save();
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Папки с чатами')),body:ListView(padding:const EdgeInsets.all(16),children:[
    const Icon(Icons.folder_copy_outlined,size:80),const Padding(padding:EdgeInsets.all(16),child:Text('Создавайте папки и переключайтесь между ними.',textAlign:TextAlign.center)),
    const ListTile(title:Text('Все чаты')),
    for(final name in widget.prefs.folders.keys)ListTile(leading:const Icon(Icons.folder_outlined),title:Text(name),subtitle:Text('${widget.prefs.folders[name]!.length} чатов'),onTap:()=>edit(name),trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:(){setState(()=>widget.prefs.folders.remove(name));widget.prefs.save();})),
    ListTile(leading:const Icon(Icons.add_circle_outline),title:const Text('Создать новую папку'),onTap:()=>edit()),
  ]));
}
