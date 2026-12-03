import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Only explicit web URLs, never executable or app/deep-link schemes.
Uri? nexWebUri(String raw) {
  final value=raw.trim();
  if(value.isEmpty||value.contains(RegExp(r'[\s\x00-\x1f\x7f\\]')))return null;
  final uri=Uri.tryParse(value.startsWith('www.')?'https://$value':value);
  if(uri==null||!['http','https'].contains(uri.scheme)||!uri.hasAuthority||uri.host.isEmpty||uri.userInfo.isNotEmpty)return null;
  return uri;
}

class NexLink {
  final int start,end;
  final Uri uri;
  const NexLink(this.start,this.end,this.uri);
}
List<NexLink> nexLinks(String text){
  final result=<NexLink>[];
  final pattern=RegExp(r'''(?:https?://|www\.)[^\s<>"']+''',caseSensitive:false);
  for(final m in pattern.allMatches(text)){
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

Future<void> openNexBrowser(BuildContext context,Uri uri) async {
  if(nexWebUri(uri.toString())==null)return;
  await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NexBrowser(initial:uri)));
}

/// Plain messages remain ordinary Text widgets. Telegram entities can provide
/// hidden text URLs; the browser displays the actual destination, not the label.
class NexLinkText extends StatefulWidget{
  final String text;
  final TextStyle? style;
  final List<NexLink> links;
  const NexLinkText(this.text,{super.key,this.style,this.links=const []});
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
      final r=TapGestureRecognizer()..onTap=()=>openNexBrowser(context,link.uri);
      recognizers.add(r);
      spans.add(TextSpan(text:widget.text.substring(link.start,link.end),style:const TextStyle(decoration:TextDecoration.underline,fontWeight:FontWeight.w600),recognizer:r));
      offset=link.end;
    }
    if(offset<widget.text.length)spans.add(TextSpan(text:widget.text.substring(offset)));
    return Text.rich(TextSpan(children:spans),style:widget.style);
  }
}

class NexBrowser extends StatefulWidget{
  final Uri initial;
  const NexBrowser({super.key,required this.initial});
  @override State<NexBrowser> createState()=>_NexBrowserState();
}
class _NexBrowserState extends State<NexBrowser>{
  WebViewController? web;
  late final TextEditingController address=TextEditingController(text:widget.initial.toString());
  late Uri current=widget.initial;
  String? error;
  int progress=0;
  bool back=false,forward=false;
  bool get supported=>Platform.isAndroid||Platform.isIOS||Platform.isMacOS;
  @override void initState(){super.initState();if(supported)initialize();}
  Future<void> initialize()async{
    try{
      final c=WebViewController(onPermissionRequest:(r)=>r.deny());
      await c.setJavaScriptMode(JavaScriptMode.unrestricted);
      // Deliberately no Javascript channels, app credentials, or file access.
      await c.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest:(r){
          if(nexWebUri(r.url)==null)return NavigationDecision.prevent;
          return NavigationDecision.navigate;
        },
        onProgress:(p){if(mounted)setState(()=>progress=p);},
        onPageStarted:(url){if(mounted){setState(()=>error=null);changed(url);}},
        onPageFinished:(url){changed(url);},
        onUrlChange:(change){if(change.url!=null)changed(change.url!);},
        onWebResourceError:(e){if(e.isForMainFrame==true&&mounted)setState(()=>error='Не удалось открыть страницу. Проверьте интернет и адрес.');},
      ));
      if(!mounted)return;
      setState(()=>web=c);
      await c.loadRequest(widget.initial);
    }catch(_){if(mounted)setState(()=>error='Не удалось запустить встроенный браузер.');}
  }
  Future<void> changed(String url)async{
    final uri=nexWebUri(url);
    if(!mounted||uri==null)return;
    setState((){current=uri;address.text=uri.toString();});
    final c=web;
    if(c==null)return;
    try{final b=await c.canGoBack(),f=await c.canGoForward();if(mounted)setState((){back=b;forward=f;});}catch(_){}
  }
  Future<void> go(String value)async{
    final trimmed=value.trim();
    final uri=nexWebUri(trimmed.contains('://')?trimmed:'https://$trimmed');
    if(uri==null){setState(()=>error='Введите действительный HTTP(S) адрес.');return;}
    try{await web?.loadRequest(uri);}catch(_){if(mounted)setState(()=>error='Не удалось загрузить страницу.');}
  }
  @override void dispose(){address.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(leading:IconButton(tooltip:'Закрыть браузер',icon:const Icon(Icons.close),onPressed:()=>Navigator.pop(context)),
      title:const Text('NEX Browser'),actions:[IconButton(tooltip:'Копировать ссылку',icon:const Icon(Icons.copy),onPressed:()=>Clipboard.setData(ClipboardData(text:current.toString())))]),
    body:SafeArea(top:false,child:Column(children:[
      Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),child:TextField(controller:address,keyboardType:TextInputType.url,autocorrect:false,
        textInputAction:TextInputAction.go,onSubmitted:go,decoration:InputDecoration(prefixIcon:Icon(current.scheme=='https'?Icons.lock_outline:Icons.warning_amber),labelText:current.host,suffixIcon:IconButton(tooltip:'Открыть',onPressed:()=>go(address.text),icon:const Icon(Icons.arrow_forward))))),
      if(current.scheme=='http')const Text('Незащищённое соединение. Android может блокировать HTTP.'),
      if(progress<100&&web!=null&&error==null)LinearProgressIndicator(value:progress/100),
      Expanded(child:!supported?const Center(child:Text('Встроенный браузер пока доступен на мобильных устройствах и macOS. Ссылку можно скопировать.')):error!=null?Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[Text(error!),TextButton(onPressed:()=>web==null?initialize():go(current.toString()),child:const Text('Повторить'))]))):web==null?const Center(child:CircularProgressIndicator()):WebViewWidget(controller:web!)),
      if(supported)Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
        IconButton(tooltip:'Назад',onPressed:back?()=>web?.goBack():null,icon:const Icon(Icons.arrow_back)),
        IconButton(tooltip:'Вперёд',onPressed:forward?()=>web?.goForward():null,icon:const Icon(Icons.arrow_forward)),
        IconButton(tooltip:'Обновить',onPressed:web==null?null:()=>web?.reload(),icon:const Icon(Icons.refresh)),
      ])
    ])));
}
