import 'package:material_ui/material_ui.dart';
import 'auth.dart';
import 'network_chat.dart';

void main() => runApp(const NexChat());
class NexChat extends StatefulWidget {
  const NexChat({super.key});
  @override State<NexChat> createState()=>_NexChatState();
}
class _NexChatState extends State<NexChat>{
  bool dark=false;
  @override Widget build(BuildContext context)=>MaterialApp(
    debugShowCheckedModeBanner:false,title:'NEXCHAT',
    theme:ThemeData(colorSchemeSeed:const Color(0xff279bd8),useMaterial3:true),
    darkTheme:ThemeData(colorSchemeSeed:const Color(0xff279bd8),brightness:Brightness.dark,useMaterial3:true),
    themeMode:dark?ThemeMode.dark:ThemeMode.light,
    home:AuthGate(builder:(profile,logout,token)=>NetworkHome(key:ValueKey(profile['id']),profile:profile,token:token,logout:logout,toggle:()=>setState(()=>dark=!dark))));
}
class Home extends StatefulWidget{
  final bool dark; final VoidCallback toggle; final Map<String,dynamic> profile; final Future<void> Function() logout;
  const Home({super.key,required this.dark,required this.toggle,required this.profile,required this.logout});
  @override State<Home> createState()=>_HomeState();
}
class _HomeState extends State<Home>{
  final search=TextEditingController();
  final names=<String>[];
  final messages=<String,List<String>>{};
  String? selected;
  bool telegram=false, searching=false;
  @override void dispose(){search.dispose();super.dispose();}
  Future<void> add() async{
    final controller=TextEditingController();
    final name=await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:const Text('Локальный черновик чата'),content:TextField(controller:controller,autofocus:true,decoration:const InputDecoration(hintText:'Название')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,controller.text.trim()),child:const Text('Создать'))]));
    controller.dispose();
    if(!mounted||name==null||name.isEmpty)return;
    setState((){if(!names.contains(name))names.add(name);selected=name;});
    if(MediaQuery.sizeOf(context).width<720)open(name);
  }
  void open(String name){
    setState(()=>selected=name);
    if(MediaQuery.sizeOf(context).width<720){
      Navigator.push(context,MaterialPageRoute(builder:(_)=>Chat(name:name,messages:messages.putIfAbsent(name,()=>[]))));
    }
  }
  Widget list()=>Column(children:[
    Padding(padding:const EdgeInsets.all(12),child:SegmentedButton<bool>(segments:const [ButtonSegment(value:false,label:Text('NEXCHAT')),ButtonSegment(value:true,label:Text('Telegram'))],selected:{telegram},onSelectionChanged:(v)=>setState(()=>telegram=v.first))),
    if(searching)Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Поиск чатов'))),
    Expanded(child:telegram?const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Telegram пока не подключён. Интеграция TDLib в разработке.',textAlign:TextAlign.center))):names.isEmpty?const Center(child:Text('Пока нет чатов. Создайте локальный черновик.')):ListView(children:[for(final n in names.where((n)=>n.toLowerCase().contains(search.text.toLowerCase()))) ListTile(selected:selected==n,leading:CircleAvatar(child:Text(n.characters.first.toUpperCase())),title:Text(n),subtitle:const Text('Локальный черновик'),onTap:()=>open(n))]))
  ]);
  @override Widget build(BuildContext context){
    final wide=MediaQuery.sizeOf(context).width>=720;
    return Scaffold(appBar:AppBar(title:const Text('NEXCHAT'),actions:[IconButton(tooltip:'Поиск',onPressed:()=>setState(()=>searching=!searching),icon:const Icon(Icons.search)),IconButton(tooltip:'Тема',onPressed:widget.toggle,icon:Icon(widget.dark?Icons.light_mode:Icons.dark_mode))]),
    drawer:Drawer(child:SafeArea(child:Column(children:[DrawerHeader(child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[CircleAvatar(radius:32,child:Icon(Icons.person,size:32)),SizedBox(height:12),Text(widget.profile['username']?.toString() ?? 'NEXCHAT'),Text(widget.profile['email']?.toString() ?? '')])),ListTile(leading:const Icon(Icons.chat),title:const Text('Чаты'),onTap:()=>Navigator.pop(context)),ListTile(leading:const Icon(Icons.palette),title:const Text('Сменить тему'),onTap:widget.toggle),ListTile(leading:const Icon(Icons.logout),title:const Text('Выйти'),onTap:() async {Navigator.pop(context); await widget.logout();})]))),
    body:wide?Row(children:[SizedBox(width:340,child:list()),const VerticalDivider(width:1),Expanded(child:selected==null||telegram?const Center(child:Text('Выберите чат')):Chat(key:ValueKey(selected),name:selected!,messages:messages.putIfAbsent(selected!,()=>[]),embedded:true))]):list(),
    floatingActionButton:telegram?null:FloatingActionButton(tooltip:'Новый черновик',onPressed:add,child:const Icon(Icons.edit)));
  }
}
class Chat extends StatefulWidget{
  final String name;final List<String> messages;final bool embedded;
  const Chat({super.key,required this.name,required this.messages,this.embedded=false});
  @override State<Chat> createState()=>_ChatState();
}
class _ChatState extends State<Chat>{
  final input=TextEditingController();
  @override void dispose(){input.dispose();super.dispose();}
  void send(){final value=input.text.trim();if(value.isEmpty)return;setState(()=>widget.messages.add(value));input.clear();}
  @override Widget build(BuildContext context){
    final colors=Theme.of(context).colorScheme;
    final content=Column(children:[Container(width:double.infinity,color:colors.secondaryContainer,padding:const EdgeInsets.all(8),child:const Text('Локальный черновик — сообщения не отправляются в сеть',textAlign:TextAlign.center)),Expanded(child:ListView(reverse:true,padding:const EdgeInsets.all(16),children:[for(final m in widget.messages.reversed) Align(alignment:Alignment.centerRight,child:Container(margin:const EdgeInsets.only(bottom:8),padding:const EdgeInsets.all(12),constraints:const BoxConstraints(maxWidth:420),decoration:BoxDecoration(color:colors.primaryContainer,borderRadius:BorderRadius.circular(16)),child:Text(m)))])),SafeArea(top:false,child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[Expanded(child:TextField(controller:input,onSubmitted:(_)=>send(),decoration:InputDecoration(hintText:'Сообщение',filled:true,border:OutlineInputBorder(borderRadius:BorderRadius.circular(24),borderSide:BorderSide.none)))),IconButton.filled(onPressed:send,icon:const Icon(Icons.send))])))]);
    final bar=AppBar(title:Row(children:[CircleAvatar(child:Text(widget.name.characters.first.toUpperCase())),const SizedBox(width:12),Expanded(child:Text(widget.name,overflow:TextOverflow.ellipsis))]),automaticallyImplyLeading:!widget.embedded);
    return widget.embedded?Column(children:[bar,Expanded(child:content)]):Scaffold(appBar:bar,body:content);
  }
}
