import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'chat_preferences.dart';

class VersionFooter extends StatelessWidget {
  const VersionFooter({super.key,required this.onDebug});
  final VoidCallback onDebug;
  @override Widget build(BuildContext context)=>GestureDetector(
    key:const ValueKey('nexchat-version-footer'),
    behavior:HitTestBehavior.opaque,onDoubleTap:onDebug,
    child:Padding(padding:const EdgeInsets.symmetric(vertical:28),child:Center(child:Text(
      'NEXCHAT для ${Platform.operatingSystem=='android'?'Android':Platform.operatingSystem=='windows'?'Windows':Platform.operatingSystem} v2.0.0 (1)',
      textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall))));
}

class DebugMenu extends StatefulWidget {
  const DebugMenu({super.key,required this.prefs,required this.base,required this.reloadChats,required this.clearChats,required this.addContact});
  final ChatPrefs prefs;
  final String base;
  final Future<void> Function() reloadChats,clearChats,addContact;
  @override State<DebugMenu> createState()=>_DebugMenuState();
}
class _DebugMenuState extends State<DebugMenu>{
  ChatPrefs get p=>widget.prefs;
  bool busy=false;
  String? result;
  Future<void> run(Future<void> Function() task) async{
    if(busy)return;
    setState((){busy=true;result=null;});
    try{await task();if(mounted)setState(()=>result='Готово');}
    catch(_){if(mounted)setState(()=>result='Операция не выполнена. Проверьте соединение.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> change(VoidCallback fn) async{
    if(busy)return;
    setState(fn);
    await run(p.save);
  }
  Future<void> config() async{
    final watch=Stopwatch()..start();
    try{
      final uri=Uri.parse(widget.base).resolve('/health');
      if(uri.scheme!='https')throw StateError('HTTPS required');
      final response=await http.get(uri).timeout(const Duration(seconds:15));
      watch.stop();
      if(response.statusCode!=200)throw StateError('HTTP');
      final data=jsonDecode(response.body);
      if(data is! Map||data['status']!='ok'||data['database']!='connected')throw StateError('Health response');
      final raw=data['revision'];
      final revision=raw is String&&RegExp(r'^[a-f0-9]{7,64}$').hasMatch(raw)?raw.substring(0,7):'не сообщается';
      p.recordDiagnostic('config.ok');
      if(mounted)await showDialog<void>(context:context,builder:(c)=>AlertDialog(
        title:const Text('Конфигурация сервера'),
        content:Text('HTTPS: OK\nAPI: доступен\nЗадержка: ${watch.elapsedMilliseconds} мс\nВерсия сервера: $revision\nБаза: ${data['database']=='connected'?'подключена':'нет данных'}'),
        actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Закрыть'))]));
    }catch(_){p.recordDiagnostic('config.error');rethrow;}
  }
  Future<void> diagnostics() async{
    final cache=PaintingBinding.instance.imageCache;
    final report=jsonEncode({'app':'NEXCHAT','version':'2.0.0+1','platform':Platform.operatingSystem,
      'rss_bytes':ProcessInfo.currentRss,'max_rss_bytes':ProcessInfo.maxRss,
      'image_cache_bytes':cache.currentSizeBytes,'image_cache_entries':cache.currentSize,
      'events':List<String>.of(p.diagnosticEvents)});
    await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:const Text('Безопасный отчёт о памяти'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
       const Text('Только числовые показатели и обезличенные события. Содержимое памяти, переписок, ключи и токены не извлекаются.'),
       const SizedBox(height:12),SelectableText(report)])),
      actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Закрыть')),TextButton(onPressed:()async{await Clipboard.setData(ClipboardData(text:report));if(c.mounted)Navigator.pop(c);},child:const Text('Копировать отчёт'))]));
  }
  Future<void> clearCache() async{
    final cache=PaintingBinding.instance.imageCache;
    cache.clear();cache.clearLiveImages();p.recordDiagnostic('cache.clear');
  }
  Widget item(String title,Future<void> Function()? task,{String? sub})=>ListTile(title:Text(title),subtitle:sub==null?null:Text(sub),enabled:task!=null&&!busy,onTap:task==null||busy?null:()=>run(task));
  Widget flag(String title,bool value,ValueChanged<bool>? fn,{String? sub})=>SwitchListTile(title:Text(title),subtitle:sub==null?null:Text(sub),value:value,onChanged:fn==null||busy?null:(v)=>change(()=>fn(v)));
  Widget group(String name,List<Widget> children)=>Card(margin:const EdgeInsets.only(bottom:14),clipBehavior:Clip.antiAlias,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Padding(padding:const EdgeInsets.fromLTRB(18,18,18,8),child:Text(name,style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w600))),
    for(var i=0;i<children.length;i++)... [if(i>0)const Divider(height:1),children[i]]
  ]));
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Меню отладки')),body:ListView(padding:const EdgeInsets.all(12),children:[
    if(busy)const LinearProgressIndicator(),
    if(result!=null)Padding(padding:const EdgeInsets.all(8),child:Text(result!)),
    group('Contacts and chats',[
      item('Импорт контактов',widget.addContact,sub:'Добавление по username, без выгрузки телефонной книги'),
      item('Перезагрузить контакты',widget.reloadChats),
      item('Сбросить контакты',null,sub:'Отдельная адресная книга пока не реализована'),
      item('Сбросить кэш чатов',widget.clearChats,sub:'Очистить список чатов и локальные копии последних сообщений'),
      item('Пометить всё как прочитанное',null,sub:'Статусы прочтения пока не подключены')]),
    group('Data',[
      item('Очистить кэш изображений',clearCache),
      item('Очистить кэш отправки файлов',null,sub:'Постоянного кэша отправки нет'),
      item('Forget all hints',null,sub:'Система подсказок отсутствует'),
      item('Reload app config',config,sub:'Проверка актуальной конфигурации API')]),
    group('App',[
      flag('Включить логирование',p.diagnosticLogging,(v){p.diagnosticLogging=v;if(!v)p.diagnosticEvents.clear();},sub:'Только безопасные события в памяти'),
      item('Make Memory Report',diagnostics,sub:'Без полного дампа памяти'),
      flag('Experimental settings',p.experimental,(v)=>p.experimental=v)]),
    group('Interface',[
      flag('Использовать жирный шрифт в чатах',p.bold,(v)=>p.bold=v),
      flag('New GPU blur',false,null,sub:'Графический эффект не подключён'),
      flag('Force Forum Tabs',false,null,sub:'Форумы ещё не реализованы'),
      flag('Frame metrics',p.frameMetrics,(v)=>p.frameMetrics=v,sub:'График времени кадра Flutter в списке и окне чатов'),
      flag('Компактный режим',p.compact,(v)=>p.compact=v)]),
    group('Camera and media',[
      flag('Включить камеру в меню вложений',p.cameraCapture,Platform.isAndroid?(v)=>p.cameraCapture=v:null,sub:'Съёмка через системную камеру Android'),
      flag('Показать двойную камеру',false,null),
      flag('Video qualities debug',false,null)]),
    group('Calls',[item('Настройки звонков',null,sub:'Движок звонков пока не подключён')]),
    group('WebView',[
      item('Очистить cookie WebView',null,sub:'Очистка cookie отдельно от других аккаунтов пока не реализована'),flag('Включить отладку WebView',false,null,sub:'Отключено для защиты данных веб-сеансов'),
      flag('Adaptive browser colors',false,null),flag('Invoice Payment',false,null,sub:'Встроенный браузер есть; оплата через него не подключена')]),
    const Padding(padding:EdgeInsets.all(12),child:Text('Отладка не изменяет серверные права доступа, не отключает E2EE и не удаляет приватные ключи.'))
  ]));
}
