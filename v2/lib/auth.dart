import 'dart:convert';
import 'dart:io';
import 'local_lock.dart';
import 'secure_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

class AuthRequestError implements Exception {
  final int status;
  final String message;
  const AuthRequestError(this.status,this.message);
  @override String toString()=>message;
}

class AuthGate extends StatefulWidget {
  final Widget Function(Map<String,dynamic>, Future<void> Function(), String) builder;
  const AuthGate({super.key, required this.builder});
  @override State<AuthGate> createState()=>_AuthGateState();
}
class _AuthGateState extends State<AuthGate> {
  static const base=String.fromEnvironment('API_URL',defaultValue:'https://nexchat-api-wxqg.onrender.com');
  final email=TextEditingController(), username=TextEditingController(), password=TextEditingController(), code=TextEditingController(), cloud=TextEditingController();
  final form=GlobalKey<FormState>();
  bool register=false,busy=false,hidden=true, verifying=false, cloudRequired=false;
  String? error,token;
  Map<String,dynamic>? profile;
  static const storage=SecureStore();
  static const sessionKey='nexchat.auth.session.v1';
  bool restoring=true;
  String? restoreError;
  @override void initState(){super.initState();restoreSession();}
  Future<void> restoreSession() async {
    if(!mounted)return;
    setState((){restoring=true;restoreError=null;});
    try {
      final saved=await storage.read(key:sessionKey);
      if(saved==null)return;
      if(!RegExp(r'^[A-Za-z0-9_-]{64}
  @override void dispose(){email.dispose();username.dispose();password.dispose();code.dispose();cloud.dispose();super.dispose();}
  Future<Map<String,dynamic>> request(String path,{Map<String,dynamic>? body,String? access,bool post=false}) async {
    final uri=Uri.parse('$base$path');
    final headers={'Content-Type':'application/json',if(access!=null)'Authorization':'Bearer $access'};
    final response=await (post?http.post(uri,headers:headers,body:jsonEncode(body??{})):http.get(uri,headers:headers)).timeout(const Duration(seconds:90));
    if(response.statusCode<200||response.statusCode>=300){
      throw AuthRequestError(response.statusCode,switch(response.statusCode){400=>'Неверный или просроченный код',401=>'Неверный email или пароль',403=>'Подтвердите email',409=>'Email или имя уже заняты',422=>'Проверьте введённые данные',429=>'Слишком много попыток',_=>'Сервер временно недоступен'});
    }
    return Map<String,dynamic>.from(jsonDecode(response.body) as Map);
  }
  Future<void> submit() async {
    if(busy||!form.currentState!.validate())return;
    setState((){busy=true;error=null;});
    try {
      final data=await request(register?'/auth/register':'/auth/login',post:true,body:{'email':email.text.trim(),'password':password.text,if(register)'username':username.text.trim(),if(!register&&cloudRequired)'cloud_password':cloud.text,if(!register)'device_name':'NEXCHAT / '+Platform.operatingSystem});
      if(data['verification_required']==true){if(mounted)setState((){verifying=true;register=false;});return;}
      if(data['cloud_password_required']==true){if(mounted)setState(()=>cloudRequired=true);return;}
      final access=data['access_token'] as String;
      final user=await request('/auth/me',access:access);
      await storage.write(key:sessionKey,value:access);
      if(!mounted)return;
      setState((){token=access;profile=user;password.clear();cloud.clear();cloudRequired=false;});
    }catch(e){if(mounted)setState(()=>error=e is AuthRequestError?e.message:'Не удалось подключиться к серверу. Попробуйте снова.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> verifyEmail() async {
    if(busy || code.text.trim().length!=43)return;
    setState((){busy=true;error=null;});
    try {
      await request('/auth/verify',post:true,body:{'token':code.text.trim()});
      if(mounted)setState((){verifying=false;register=false;code.clear();});
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> resend() async {
    if(busy)return;
    setState((){busy=true;error=null;});
    try {
      await request('/auth/resend',post:true,body:{'email':email.text.trim(),'password':password.text});
      if(mounted)setState(()=>verifying=true);
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> logout() async {
    final access=token;
    try{
      if(access!=null){try{await request('/auth/logout',post:true,access:access);}on AuthRequestError catch(e){if(e.status!=401)rethrow;}}
      await storage.delete(key:sessionKey);
    }
    catch(_){if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось завершить сессию на сервере. Повторите попытку.')));}return;}
    if(mounted)setState((){profile=null;token=null;error=null;});
  }
  @override Widget build(BuildContext context){
    if(restoring)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if(restoreError!=null)return Scaffold(body:SafeArea(child:Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[Text(restoreError!),FilledButton(onPressed:restoreSession,child:const Text('Повторить')),TextButton(onPressed:forgetSession,child:const Text('Забыть сеанс на этом устройстве'))])))));
    if(profile!=null)return PinGate(key:ValueKey(profile!['id']),uid:profile!['id'].toString(),logout:logout,child:widget.builder(profile!,logout,token!));
    if(verifying)return Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.mark_email_unread_outlined,size:64),const Text('Подтверждение почты'),const Text('Вставьте код из письма NEXCHAT'),TextField(controller:code,enabled:!busy,autocorrect:false,decoration:const InputDecoration(labelText:'Код подтверждения')),if(error!=null)Text(error!),FilledButton(onPressed:busy?null:verifyEmail,child:const Text('Подтвердить')),TextButton(onPressed:busy?null:resend,child:const Text('Отправить повторно')),TextButton(onPressed:busy?null:()=>setState(()=>verifying=false),child:const Text('Назад'))]))))));
    return Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Icon(Icons.send_rounded,size:72,color:Theme.of(context).colorScheme.primary),
      const SizedBox(height:20),Text('NEXCHAT',textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineLarge),
      Text(register?'Создайте аккаунт':'Войдите в аккаунт',textAlign:TextAlign.center),const SizedBox(height:28),
      TextFormField(controller:email,enabled:!busy,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Email',prefixIcon:Icon(Icons.email_outlined),border:OutlineInputBorder()),validator:(v)=>v==null||!v.contains('@')?'Введите email':null),
      if(register)...[const SizedBox(height:12),TextFormField(controller:username,enabled:!busy,decoration:const InputDecoration(labelText:'Имя пользователя',prefixIcon:Icon(Icons.person_outline),border:OutlineInputBorder()),validator:(v)=>!RegExp(r'^[a-z0-9_]{3,32}$').hasMatch(v??'')?'3–32 символа: a–z, 0–9, _':null)],
      const SizedBox(height:12),TextFormField(controller:password,enabled:!busy,obscureText:hidden,decoration:InputDecoration(labelText:'Пароль',prefixIcon:const Icon(Icons.lock_outline),border:const OutlineInputBorder(),suffixIcon:IconButton(onPressed:()=>setState(()=>hidden=!hidden),icon:Icon(hidden?Icons.visibility:Icons.visibility_off))),validator:(v)=>v==null||v.isEmpty||(register&&v.length<12)||v.length>128?'Проверьте пароль (при регистрации от 12 символов)':null,onFieldSubmitted:(_)=>submit()),
      if(!register&&cloudRequired)TextFormField(controller:cloud,obscureText:true,enabled:!busy,decoration:const InputDecoration(labelText:'Облачный пароль'),validator:(v)=>v==null||v.isEmpty?'Введите облачный пароль':null,onFieldSubmitted:(_)=>submit()),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      const SizedBox(height:20),FilledButton(onPressed:busy?null:submit,child:busy?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):Text(register?'Зарегистрироваться':'Войти')),
      if(!register)TextButton(onPressed:busy?null:resend,child:const Text('Получить код подтверждения')),
      TextButton(onPressed:busy?null:()=>setState((){register=!register;cloudRequired=false;cloud.clear();error=null;}),child:Text(register?'Уже есть аккаунт? Войти':'Нет аккаунта? Регистрация'))
    ])))))));
  }
}
).hasMatch(saved)){
        await storage.delete(key:sessionKey);return;
      }
      try {
        final user=await request('/auth/me',access:saved);
        if(mounted)setState((){token=saved;profile=user;});
      } on AuthRequestError catch(e) {
        if(e.status==401){await storage.delete(key:sessionKey);if(mounted)setState(()=>error='Срок сеанса истёк. Войдите снова.');}
        else {rethrow;}
      }
    }catch(_){if(mounted)setState(()=>restoreError='Не удалось восстановить сеанс. Проверьте соединение или защищённое хранилище.');}
    finally{if(mounted)setState(()=>restoring=false);}
  }
  Future<void> forgetSession() async {
    if(restoring)return;
    setState(()=>restoring=true);
    try{await storage.delete(key:sessionKey);if(mounted)setState(()=>restoreError=null);}
    catch(_){if(mounted)setState(()=>restoreError='Не удалось удалить сохранённый сеанс.');}
    finally{if(mounted)setState(()=>restoring=false);}
  }
  @override void dispose(){email.dispose();username.dispose();password.dispose();code.dispose();cloud.dispose();super.dispose();}
  Future<Map<String,dynamic>> request(String path,{Map<String,dynamic>? body,String? access,bool post=false}) async {
    final uri=Uri.parse('$base$path');
    final headers={'Content-Type':'application/json',if(access!=null)'Authorization':'Bearer $access'};
    final response=await (post?http.post(uri,headers:headers,body:jsonEncode(body??{})):http.get(uri,headers:headers)).timeout(const Duration(seconds:90));
    if(response.statusCode<200||response.statusCode>=300){
      throw Exception(switch(response.statusCode){400=>'Неверный или просроченный код',401=>'Неверный email или пароль',403=>'Подтвердите email',409=>'Email или имя уже заняты',422=>'Проверьте введённые данные',429=>'Слишком много попыток',_=>'Сервер временно недоступен'});
    }
    return Map<String,dynamic>.from(jsonDecode(response.body) as Map);
  }
  Future<void> submit() async {
    if(busy||!form.currentState!.validate())return;
    setState((){busy=true;error=null;});
    try {
      final data=await request(register?'/auth/register':'/auth/login',post:true,body:{'email':email.text.trim(),'password':password.text,if(register)'username':username.text.trim(),if(!register&&cloudRequired)'cloud_password':cloud.text,if(!register)'device_name':'NEXCHAT / '+Platform.operatingSystem});
      if(data['verification_required']==true){if(mounted)setState((){verifying=true;register=false;});return;}
      if(data['cloud_password_required']==true){if(mounted)setState(()=>cloudRequired=true);return;}
      final access=data['access_token'] as String;
      final user=await request('/auth/me',access:access);
      if(!mounted)return;
      setState((){token=access;profile=user;password.clear();cloud.clear();cloudRequired=false;});
    }catch(e){if(mounted)setState(()=>error=e is Exception&&e.toString().startsWith('Exception: ')?e.toString().substring(11):'Не удалось подключиться к серверу. Попробуйте снова.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> verifyEmail() async {
    if(busy || code.text.trim().length!=43)return;
    setState((){busy=true;error=null;});
    try {
      await request('/auth/verify',post:true,body:{'token':code.text.trim()});
      if(mounted)setState((){verifying=false;register=false;code.clear();});
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> resend() async {
    if(busy)return;
    setState((){busy=true;error=null;});
    try {
      await request('/auth/resend',post:true,body:{'email':email.text.trim(),'password':password.text});
      if(mounted)setState(()=>verifying=true);
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> logout() async {
    final access=token;
    try{if(access!=null)await request('/auth/logout',post:true,access:access);}
    catch(_){if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось завершить сессию на сервере. Повторите попытку.')));}return;}
    if(mounted)setState((){profile=null;token=null;error=null;});
  }
  @override Widget build(BuildContext context){
    if(profile!=null)return PinGate(key:ValueKey(profile!['id']),uid:profile!['id'].toString(),logout:logout,child:widget.builder(profile!,logout,token!));
    if(verifying)return Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.mark_email_unread_outlined,size:64),const Text('Подтверждение почты'),const Text('Вставьте код из письма NEXCHAT'),TextField(controller:code,enabled:!busy,autocorrect:false,decoration:const InputDecoration(labelText:'Код подтверждения')),if(error!=null)Text(error!),FilledButton(onPressed:busy?null:verifyEmail,child:const Text('Подтвердить')),TextButton(onPressed:busy?null:resend,child:const Text('Отправить повторно')),TextButton(onPressed:busy?null:()=>setState(()=>verifying=false),child:const Text('Назад'))]))))));
    return Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Icon(Icons.send_rounded,size:72,color:Theme.of(context).colorScheme.primary),
      const SizedBox(height:20),Text('NEXCHAT',textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineLarge),
      Text(register?'Создайте аккаунт':'Войдите в аккаунт',textAlign:TextAlign.center),const SizedBox(height:28),
      TextFormField(controller:email,enabled:!busy,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Email',prefixIcon:Icon(Icons.email_outlined),border:OutlineInputBorder()),validator:(v)=>v==null||!v.contains('@')?'Введите email':null),
      if(register)...[const SizedBox(height:12),TextFormField(controller:username,enabled:!busy,decoration:const InputDecoration(labelText:'Имя пользователя',prefixIcon:Icon(Icons.person_outline),border:OutlineInputBorder()),validator:(v)=>!RegExp(r'^[a-z0-9_]{3,32}$').hasMatch(v??'')?'3–32 символа: a–z, 0–9, _':null)],
      const SizedBox(height:12),TextFormField(controller:password,enabled:!busy,obscureText:hidden,decoration:InputDecoration(labelText:'Пароль',prefixIcon:const Icon(Icons.lock_outline),border:const OutlineInputBorder(),suffixIcon:IconButton(onPressed:()=>setState(()=>hidden=!hidden),icon:Icon(hidden?Icons.visibility:Icons.visibility_off))),validator:(v)=>v==null||v.isEmpty||(register&&v.length<12)||v.length>128?'Проверьте пароль (при регистрации от 12 символов)':null,onFieldSubmitted:(_)=>submit()),
      if(!register&&cloudRequired)TextFormField(controller:cloud,obscureText:true,enabled:!busy,decoration:const InputDecoration(labelText:'Облачный пароль'),validator:(v)=>v==null||v.isEmpty?'Введите облачный пароль':null,onFieldSubmitted:(_)=>submit()),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      const SizedBox(height:20),FilledButton(onPressed:busy?null:submit,child:busy?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):Text(register?'Зарегистрироваться':'Войти')),
      if(!register)TextButton(onPressed:busy?null:resend,child:const Text('Получить код подтверждения')),
      TextButton(onPressed:busy?null:()=>setState((){register=!register;cloudRequired=false;cloud.clear();error=null;}),child:Text(register?'Уже есть аккаунт? Войти':'Нет аккаунта? Регистрация'))
    ])))))));
  }
}
