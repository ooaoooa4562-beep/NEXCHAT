import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'chat_preferences.dart';
import 'play_billing.dart';

Future<void> refreshPremium(ChatPrefs prefs,String base,String token)async{
 final u=Uri.parse('$base/premium');
 if(u.scheme!='https')throw StateError('HTTPS required');
 final r=await http.get(u,headers:{'Authorization':'Bearer $token'}).timeout(const Duration(seconds:15));
 if(r.statusCode!=200)throw StateError('Premium unavailable');
 final m=jsonDecode(r.body) as Map;
 prefs.updatePremium(m['active']==true?DateTime.tryParse(m['until'].toString()):null);
}
const premiumEmoji=['🤩','🥳','😎','🫠','🫡','🤯','🥹','🫶','💎','✨','🌟','🪐','🚀','👑','🦋','🐉','🦄','⚡','🔥','💜','💙','💚','🖤','💫','🎉','🎮','🎧','🪩','🌈','🌌'];
class PremiumScreen extends StatefulWidget{
 final ChatPrefs prefs;
 final String base,token;
 final PlayBilling billing;
 const PremiumScreen({super.key,required this.prefs,required this.base,required this.token,required this.billing});
 @override State<PremiumScreen> createState()=>_PremiumScreenState();
}
class _PremiumScreenState extends State<PremiumScreen>{
 late final TextEditingController reply;
 bool busy=false;
 String? status;
 ChatPrefs get p=>widget.prefs;
 @override void initState(){super.initState();reply=TextEditingController(text:p.autoReplyText);widget.billing.addListener(billingChanged);widget.billing.load();}
 void billingChanged(){if(mounted)setState((){});}
 @override void dispose(){widget.billing.removeListener(billingChanged);reply.dispose();super.dispose();}
 Future<void> load()async{
  setState(()=>busy=true);
  try{await refreshPremium(p,widget.base,widget.token);if(mounted)setState(()=>status=null);}
  catch(_){if(mounted)setState(()=>status='Не удалось проверить подписку');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> save(bool enabled)async{
  if(!p.premium)return;
  final value=reply.text.trim();
  if(value.isEmpty||utf8.encode(value).length>500){setState(()=>status='Введите ответ до 500 байт');return;}
  p.autoReply=enabled;p.autoReplyText=value;
  try{await p.save();if(mounted)setState(()=>status='Настройки сохранены');}
  catch(_){if(mounted)setState(()=>status='Ошибка сохранения');}
 }
 Widget benefit(IconData i,String t,String s)=>ListTile(leading:Icon(i,color:const Color(0xff9673ee)),title:Text(t),subtitle:Text(s));
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('NEXUS Premium')),body:ListView(padding:const EdgeInsets.all(20),children:[
  const Icon(Icons.workspace_premium,size:84,color:Color(0xff9673ee)),
  Center(child:Text('NEXUS Premium',style:Theme.of(context).textTheme.headlineMedium)),
  Center(child:Text(widget.billing.product==null?r'$0.99 / месяц (планируемая цена)':'${widget.billing.product!.price} / месяц')),
  const Text('Автоматическое ежемесячное продление. Отменить можно в разделе подписок Google Play.'),
  const SizedBox(height:16),
  Center(child:Text(p.premium?'Активна до ${p.premiumUntil!.toLocal()}':'Подписка не активна')),
  benefit(Icons.quickreply_outlined,'Автоответчик','Ответ в открытом чате, не чаще раза в сутки на чат'),
  benefit(Icons.notes,'Вдвое длиннее сообщения','5600 байт UTF-8 вместо 2800'),
  benefit(Icons.emoji_emotions_outlined,'Расширенная панель эмодзи','Дополнительная коллекция обычных Unicode-эмодзи'),
  benefit(Icons.high_quality,'Видео 2K / 120 FPS','Экспорт оригинала и проверка характеристик на Android; качество зависит от файла'),
  if(p.premium)...[
   const Divider(),TextField(controller:reply,maxLength:200,maxLines:3,decoration:const InputDecoration(labelText:'Текст автоответчика')),
   SwitchListTile(title:const Text('Автоответчик'),value:p.autoReply,onChanged:busy?null:save),
   TextButton(onPressed:busy?null:()=>save(p.autoReply),child:const Text('Сохранить ответ')),
  ]else FilledButton(onPressed:widget.billing.available&&!widget.billing.busy&&!widget.billing.pending?widget.billing.buy:null,child:Text(widget.billing.pending?'Ожидание оплаты':'Подключить через Google Play')),
  if(widget.billing.available)TextButton(onPressed:widget.billing.busy?null:widget.billing.restore,child:const Text('Восстановить покупки')),
  if(widget.billing.error!=null)Text(widget.billing.error!),
  if(widget.billing.busy)const LinearProgressIndicator(),
  TextButton(onPressed:busy||widget.billing.busy?null:()async{await load();await widget.billing.load();},child:const Text('Обновить статус подписки')),
  if(busy)const LinearProgressIndicator(),if(status!=null)Text(status!),
 ]));
}
