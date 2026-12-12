import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:path_provider/path_provider.dart';
import 'secure_store.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Only explicit web URLs, never executable or app/deep-link schemes.
Uri? nexWebUri(String raw) {
  final value=raw.trim();
  if(value.isEmpty||value.length>8192||value.contains(RegExp(r'[\s\x00-\x1f\x7f\\\u202a-\u202e\u2066-\u2069]')))return null;
  final uri=Uri.tryParse(value.toLowerCase().startsWith('www.')?'https://$value':value);
  if(uri==null||!['http','https'].contains(uri.scheme)||!uri.hasAuthority||uri.host.isEmpty||uri.authority.contains('@'))return null;
  return uri;
}

class NexLink {
  final int start,end;
  final Uri uri;
  const NexLink(this.start,this.end,this.uri);
}
final _webPattern=RegExp(r'''(?:https?://|www\.)[^\s<>"']+''',caseSensitive:false);
List<NexLink> nexLinks(String text){
  final result=<NexLink>[];
  for(final m in _webPattern.allMatches(text)){
    var value=m.group(0)!;
    while(value.isNotEmpty&&RegExp(r'[.,!?;:\u3002]$').hasMatch(value)){value=value.substring(0,value.length-1);}
    for(final pair in const [['(',')'],['[',']'],['{','}']]){
      while(value.endsWith(pair[1])&&pair[1].allMatches(value).length>pair[0].allMatches(value).length){
        value=value.substring(0,value.length-1);
      }
    }
    final uri=nexWebUri(value);
    if(uri!=null)result.add(NexLink(m.start,m.start+value.length,uri));
  }
  return result;
}

Future<void> openNexBrowser(BuildContext context,Uri uri,String account) async {
  if(nexWebUri(uri.toString())==null)return;
  await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NexBrowser(initial:uri,account:account)));
}

/// Plain messages remain ordinary Text widgets. Telegram entities can provide
/// hidden text URLs; the browser displays the actual destination, not the label.
class NexLinkText extends StatefulWidget{
  final String text,account;
  final TextStyle? style;
  final List<NexLink> links;
  const NexLinkText(this.text,{super.key,required this.account,this.style,this.links=const []});
  @override State<NexLinkText> createState()=>_NexLinkTextState();
}
class _NexLinkTextState extends State<NexLinkText>{
  final recognizers=<TapGestureRecognizer>[];
  void clear(){for(final r in recognizers){r.dispose();}recognizers.clear();}
  @override void dispose(){clear();super.dispose();}
  @override Widget build(BuildContext context){
    clear();
    final explicit=widget.links.where((l)=>l.start>=0&&l.end>l.start&&l.end<=widget.text.length&&nexWebUri(l.uri.toString())!=null).toList();
    final links=[...explicit,...nexLinks(widget.text).where((l)=>!explicit.any((e)=>e.start<l.end&&l.start<e.end))]..sort((a,b)=>a.start.compareTo(b.start));
    if(links.isEmpty)return Text(widget.text,style:widget.style);
    var offset=0;
    final spans=<InlineSpan>[];
    for(final link in links){
      if(link.start<offset)continue;
      if(link.start>offset)spans.add(TextSpan(text:widget.text.substring(offset,link.start)));
      final r=TapGestureRecognizer()..onTap=()=>openNexBrowser(context,link.uri,widget.account);
      recognizers.add(r);
      spans.add(TextSpan(text:widget.text.substring(link.start,link.end),style:const TextStyle(decoration:TextDecoration.underline,fontWeight:FontWeight.w600),recognizer:r));
      offset=link.end;
    }
    if(offset<widget.text.length)spans.add(TextSpan(text:widget.text.substring(offset)));
    return Text.rich(TextSpan(children:spans),style:widget.style);
  }
}

class VisitHistory {
  VisitHistory(this.account);
  final String account;
  static const store=SecureStore();
  String get key=>'nexchat.browser.history.v1.$account';
  List<String> entries=[];
  Future<void> load() async {
    final raw=await store.read(key:key);
    if(raw==null){entries=[];return;}entries=(jsonDecode(raw) as List).whereType<String>().where((s)=>nexWebUri(s)!=null).take(80).toList();
  }
  Future<void> visit(Uri uri) async {
    if(nexWebUri(uri.toString())==null)return;
    final value=uri.toString();
    entries=[value,...entries.where((s)=>s!=value).take(79)];
    await store.write(key:key,value:jsonEncode(entries));
  }
  Future<void> clear() async {entries=[];await store.delete(key:key);}
}

class _BrowserTab {
  _BrowserTab(this.uri);
  Uri uri;
  InAppWebViewController? web;
  int progress=0;
  bool back=false,forward=false;
  String? error;
}

class NexBrowser extends StatefulWidget {
  const NexBrowser({super.key,required this.initial,required this.account});
  final Uri initial;
  final String account;
  @override State<NexBrowser> createState()=>_NexBrowserState();
}

class _NexBrowserState extends State<NexBrowser>{
  final tabs=<_BrowserTab>[];
  final address=TextEditingController();
  late final history=VisitHistory(widget.account);
  WebViewEnvironment? environment;
  int index=0;
  bool ready=false,fullscreen=false;
  String? error;
  _BrowserTab get active=>tabs[index];

  @override void initState(){super.initState();initialize();}
  Future<void> initialize()async{
    try{
      final initial=nexWebUri(widget.initial.toString());
      if(initial==null)throw const FormatException();
      if(Platform.isWindows){
        if(await WebViewEnvironment.getAvailableVersion()==null){
          throw UnsupportedError('Для NEX Browser требуется Microsoft Edge WebView2 Runtime.');
        }
        final dir=await getApplicationSupportDirectory();
        final scope=base64Url.encode(utf8.encode(widget.account));
        final folder=await Directory('${dir.path}/browser/$scope').create(recursive:true);
        environment=await WebViewEnvironment.create(settings:WebViewEnvironmentSettings(userDataFolder:folder.path));
      }
      await history.load();
      if(!mounted){await releaseEnvironment();return;}
      add(initial);setState(()=>ready=true);
    }catch(e){if(mounted)setState(()=>error=e is UnsupportedError?e.message:'Не удалось открыть встроенный браузер');}
  }
  void add(Uri uri){
    if(tabs.length>=4||nexWebUri(uri.toString())==null)return;
    setState((){tabs.add(_BrowserTab(uri));index=tabs.length-1;address.text=uri.toString();});
  }
  void select(int i)=>setState((){index=i;address.text=active.uri.toString();});
  void close(int i){
    if(tabs.length==1){Navigator.pop(context);return;}
    final current=active;
    setState((){tabs.removeAt(i);index=tabs.contains(current)?tabs.indexOf(current):i.clamp(0,tabs.length-1);address.text=active.uri.toString();});
  }
  Future<void> go(String value)async{
    final raw=value.trim();
    final uri=nexWebUri(raw.contains('://')?raw:'https://$raw');
    if(uri==null){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Введите адрес HTTP или HTTPS')));return;}
    final tab=active;
    try{await tab.web?.loadUrl(urlRequest:URLRequest(url:WebUri(uri.toString())));}
    catch(_){if(mounted)setState(()=>tab.error='Не удалось загрузить страницу');}
  }
  Future<void> newTab()async{
    String value='';
    final input=await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:const Text('Новая вкладка'),
      content:TextField(autofocus:true,keyboardType:TextInputType.url,onChanged:(s)=>value=s,onSubmitted:(s)=>Navigator.pop(c,s)),
      actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,value),child:const Text('Открыть'))]));
    if(input==null||!mounted)return;
    final uri=nexWebUri(input.contains('://')?input:'https://${input.trim()}');
    if(uri!=null)add(uri);else ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Некорректный адрес')));
  }
  Future<void> showVisits()async{
    final chosen=await showModalBottomSheet<String>(context:context,builder:(c)=>SafeArea(child:Column(children:[
      ListTile(title:const Text('История посещений'),trailing:IconButton(tooltip:'Очистить историю',icon:const Icon(Icons.delete_outline),onPressed:()async{await history.clear();if(c.mounted)Navigator.pop(c);})),
      if(history.entries.isEmpty)const Text('История пуста'),
      Expanded(child:ListView.builder(itemCount:history.entries.length,itemBuilder:(_,i)=>ListTile(
        title:Text(history.entries[i],maxLines:2,overflow:TextOverflow.ellipsis),onTap:()=>Navigator.pop(c,history.entries[i])))),
    ])));
    if(mounted&&chosen!=null)await go(chosen);
  }
  Future<void> changed(_BrowserTab tab,WebUri? url,{bool remember=false})async{
    final uri=nexWebUri(url?.toString()??'');
    if(uri==null||!mounted||!tabs.contains(tab))return;
    final web=tab.web;
    setState((){tab.uri=uri;if(tab==active)address.text=uri.toString();});
    if(remember && tab.error==null){
      try{await history.visit(uri);}catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Историю сохранить не удалось')));}
    }
    final back=await web?.canGoBack()??false,forward=await web?.canGoForward()??false;
    if(mounted&&tabs.contains(tab)&&tab.uri==uri)setState((){tab.back=back;tab.forward=forward;});
  }
  Widget surface(_BrowserTab tab)=>Stack(key:ObjectKey(tab),children:[
    Positioned.fill(child:InAppWebView(
      webViewEnvironment:environment,
      initialUrlRequest:URLRequest(url:WebUri(tab.uri.toString())),
      initialSettings:InAppWebViewSettings(
        useShouldOverrideUrlLoading:true,allowFileAccess:false,allowContentAccess:false,
        allowFileAccessFromFileURLs:false,allowUniversalAccessFromFileURLs:false,
        mixedContentMode:MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,thirdPartyCookiesEnabled:false,
        javaScriptCanOpenWindowsAutomatically:false,supportMultipleWindows:false,
        isInspectable:false,geolocationEnabled:false,mediaPlaybackRequiresUserGesture:true,
      ),
      onWebViewCreated:(c)=>tab.web=c,
      shouldOverrideUrlLoading:(_,navigation)async=>nexWebUri(navigation.request.url?.toString()??'')==null?NavigationActionPolicy.CANCEL:NavigationActionPolicy.ALLOW,
      onPermissionRequest:(_,req)async=>PermissionResponse(resources:req.resources,action:PermissionResponseAction.DENY),
      onProgressChanged:(_,p){if(mounted)setState(()=>tab.progress=p);},
      onLoadStart:(_,url){if(mounted)setState(()=>tab.error=null);changed(tab,url);},
      onLoadStop:(_,url)=>changed(tab,url,remember:true),
      onUpdateVisitedHistory:(_,url,reload)=>changed(tab,url),
      onReceivedHttpError:(_,req,response){if(mounted&&req.isForMainFrame==true)setState(()=>tab.error='Ошибка загрузки HTTP ${response.statusCode}');},
      onReceivedError:(_,req,e){if(mounted&&req.isForMainFrame==true)setState(()=>tab.error='Не удалось загрузить страницу');},
    )),
    if(tab.error!=null)Positioned.fill(child:ColoredBox(color:Theme.of(context).scaffoldBackgroundColor,child:Center(child:TextButton(
      onPressed:()=>tab.web?.reload(),child:Text('${tab.error}. Повторить'))))),
  ]);
  Future<void> setFullscreen(bool value) async {
    if(Platform.isWindows){
      await windowManager.ensureInitialized();
      await windowManager.setFullScreen(value);
    }else if(Platform.isAndroid || Platform.isIOS){
      await SystemChrome.setEnabledSystemUIMode(value?SystemUiMode.immersiveSticky:SystemUiMode.edgeToEdge);
    }
    if(mounted)setState(()=>fullscreen=value);
  }
  Future<void> releaseEnvironment() async {
    final env=environment;
    environment=null;
    try { await env?.dispose(); }
    on MissingPluginException { /* The native engine already released its channels. */ }
  }
  @override void dispose(){
    if(fullscreen){if(Platform.isWindows){windowManager.setFullScreen(false);}else if(Platform.isAndroid||Platform.isIOS){SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);}}
    address.dispose();unawaited(releaseEnvironment());super.dispose();
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:fullscreen?null:AppBar(title:const Text('NEX Browser'),actions:[
      if(ready)IconButton(tooltip:'История посещений',icon:const Icon(Icons.history),onPressed:showVisits),
      if(ready)IconButton(tooltip:'Копировать ссылку',icon:const Icon(Icons.copy),onPressed:()=>Clipboard.setData(ClipboardData(text:active.uri.toString()))),
    ]),
    body:!ready?Center(child:error!=null?Text(error!):const CircularProgressIndicator()):SafeArea(child:Column(children:[
      if(!fullscreen)...[
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for(var i=0;i<tabs.length;i++)InputChip(selected:i==index,label:Text(tabs[i].uri.host),onPressed:()=>select(i),onDeleted:()=>close(i)),
          IconButton(tooltip:'Новая вкладка',onPressed:tabs.length<4?newTab:null,icon:const Icon(Icons.add)),
        ])),
        TextField(controller:address,autocorrect:false,keyboardType:TextInputType.url,onSubmitted:go,decoration:InputDecoration(
          prefixIcon:Icon(active.uri.scheme=='https'?Icons.lock_outline:Icons.warning_amber),suffixIcon:IconButton(tooltip:'Открыть адрес',onPressed:()=>go(address.text),icon:const Icon(Icons.arrow_forward)))),
      ],
      if(active.progress<100&&active.error==null)LinearProgressIndicator(value:active.progress==0?null:active.progress/100),
      Expanded(child:IndexedStack(index:index,children:[for(final tab in tabs)surface(tab)])),
      Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
        if(!fullscreen)...[IconButton(tooltip:'Назад',onPressed:active.back?()=>active.web?.goBack():null,icon:const Icon(Icons.arrow_back)),
          IconButton(tooltip:'Вперёд',onPressed:active.forward?()=>active.web?.goForward():null,icon:const Icon(Icons.arrow_forward)),
          IconButton(tooltip:'Обновить',onPressed:()=>active.web?.reload(),icon:const Icon(Icons.refresh))],
        IconButton(tooltip:fullscreen?'Выйти из полноэкранного режима':'На весь экран',onPressed:()=>setFullscreen(!fullscreen),icon:Icon(fullscreen?Icons.fullscreen_exit:Icons.fullscreen)),
      ]),
    ])));
}
