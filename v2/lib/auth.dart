import 'nex_style.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'local_lock.dart';
import 'account_recovery.dart';
import 'secure_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

class AuthRequestError implements Exception {
  final int status;
  final String message;
  final String detail;
  const AuthRequestError(this.status,this.message,[this.detail='']);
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
  bool checkingConnection=false;
  String? connectionResult;
  String? restoreError;
  @override void initState(){super.initState();restoreSession();}
  Future<void> restoreSession() async {
    if(!mounted)return;
    setState((){restoring=true;restoreError=null;});
    try {
      final saved=await storage.read(key:sessionKey);
      if(saved==null)return;
      if(saved.length!=64||!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(saved)){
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
  String get normalizedEmail=>email.text.trim().toLowerCase();
  String get normalizedCode=>code.text.replaceAll(RegExp(r'\s+'),'');
  Future<Map<String,dynamic>> request(String path,{Map<String,dynamic>? body,String? access,bool post=false}) async {
    final uri=Uri.parse('$base$path');
    if(uri.scheme!='https'||uri.userInfo.isNotEmpty)throw const AuthRequestError(0,'Для NEXCHAT API требуется HTTPS');
    final headers={'Content-Type':'application/json',if(access!=null)'Authorization':'Bearer $access'};
    try {
      final response=await (post?http.post(uri,headers:headers,body:jsonEncode(body??{})):http.get(uri,headers:headers)).timeout(const Duration(seconds:120));
      Map<String,dynamic> data={};
      try{data=Map<String,dynamic>.from(jsonDecode(response.body) as Map);}catch(_){}
      if(response.statusCode<200||response.statusCode>=300){
        final detail=data['detail'] is String?data['detail'] as String:'';
        final message=switch(detail){
          'Email already verified'=>'Эта почта уже подтверждена. Войдите в свой аккаунт.',
          'Username already taken'=>'Это имя пользователя занято. Выберите другое.',
          'Email service not configured'=>'Служба отправки писем ещё не настроена.',
          'Email delivery unavailable'=>'Не удалось отправить письмо. Повторите запрос кода.',
          'Database temporarily unavailable'=>'База данных временно недоступна. Повторите попытку.',
          'Code does not match registration'=>'Код не соответствует этой почте или паролю.',
          _=>switch(response.statusCode){
            400=>'Неверный или просроченный код. Используйте код из последнего письма.',
            401=>'Неверный email или пароль',
            403=>'Подтвердите email',
            409=>'Email или имя пользователя уже заняты',
            422=>'Проверьте почту, имя пользователя и пароль',
            429=>'Слишком много попыток. Повторите позже.',
            _=>'Сервер временно недоступен (HTTP ${response.statusCode}).'
          }
        };
        throw AuthRequestError(response.statusCode,message,detail);
      }
      if(data.isEmpty)throw const AuthRequestError(0,'Сервер вернул неожиданный ответ. Проверьте подключение.');
      return data;
    } on TimeoutException {
      throw const AuthRequestError(0,'Сервер не ответил вовремя. Запрос мог быть выполнен. Проверьте почту или повторите вход.');
    } on SocketException {
      throw const AuthRequestError(0,'Не удалось подключиться к серверу. Проверьте интернет или доступность сервера.');
    } on HandshakeException {
      throw const AuthRequestError(0,'Ошибка защищённого подключения. Проверьте дату и время устройства.');
    } on http.ClientException {
      throw const AuthRequestError(0,'Соединение с сервером не установлено. Проверьте сеть.');
    }
  }
  Future<void> checkConnection() async {
    if(checkingConnection||busy)return;
    setState((){checkingConnection=true;connectionResult=null;});
    try{
      final status=await request('/health');
      if(mounted)setState(()=>connectionResult=status['status']=='ok'&&status['database']=='connected'?'Сервер и база данных доступны.':'Сервер ответил, но не готов к работе.');
    }catch(e){if(mounted)setState(()=>connectionResult=e is AuthRequestError?e.message:'Сервер недоступен из этой сети.');}
    finally{if(mounted)setState(()=>checkingConnection=false);}
  }
  Future<void> loginNow() async {
    final data=await request('/auth/login',post:true,body:{
      'email':normalizedEmail,'password':password.text,
      if(cloudRequired)'cloud_password':cloud.text,
      'device_name':'NEXCHAT / '+Platform.operatingSystem});
    if(!mounted)return;
    if(data['cloud_password_required']==true){setState((){cloudRequired=true;verifying=false;register=false;});return;}
    final access=data['access_token'] as String;
    final user=await request('/auth/me',access:access);
    await storage.write(key:sessionKey,value:access);
    if(!mounted)return;
    setState((){token=access;profile=user;password.clear();cloud.clear();code.clear();cloudRequired=false;verifying=false;register=false;});
  }
  Future<void> submit() async {
    if(busy||!(form.currentState?.validate()??false))return;
    setState((){busy=true;error=null;connectionResult=null;});
    try{
      if(register){
        final data=await request('/auth/register',post:true,body:{'email':normalizedEmail,'password':password.text,'username':username.text.trim().toLowerCase()});
        if(data['verification_required']==true&&mounted)setState((){verifying=true;register=false;code.clear();});
      }else{await loginNow();}
    }on AuthRequestError catch(e){
      if(!mounted)return;
      setState((){
        error=e.message;
        if(!register&&e.status==403&&e.detail=='Verify email first'){verifying=true;code.clear();error='Введите код из письма или запросите новый.';}
        if(e.detail=='Email already verified'){register=false;cloudRequired=false;}
      });
    }catch(_){if(mounted)setState(()=>error='Не удалось завершить вход. Повторите попытку.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> verifyEmail() async {
    if(busy)return;
    if(!RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(normalizedCode)){
      setState(()=>error='Скопируйте полный код из последнего письма (43 символа).');return;
    }
    setState((){busy=true;error=null;});
    try{
      await request('/auth/verify',post:true,body:{'token':normalizedCode,'email':normalizedEmail,'password':password.text});
      if(!mounted)return;
      setState((){verifying=false;register=false;code.clear();});
      await loginNow();
    }catch(e){if(mounted)setState(()=>error=e is AuthRequestError?e.message:'Не удалось завершить подтверждение. Повторите вход.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> resend() async {
    if(busy)return;
    if(normalizedEmail.isEmpty||!normalizedEmail.contains('@')||password.text.isEmpty){
      setState(()=>error='Введите почту и пароль, которые указали при регистрации.');return;
    }
    setState((){busy=true;error=null;});
    try{
      final data=await request('/auth/resend',post:true,body:{'email':normalizedEmail,'password':password.text});
      if(!mounted)return;
      if(data['already_verified']==true){
        setState((){verifying=false;register=false;code.clear();});
        await loginNow();
      }else{setState((){verifying=true;code.clear();error='Новое письмо отправлено. Используйте только последний код.';});}
    }catch(e){if(mounted)setState(()=>error=e is AuthRequestError?e.message:'Не удалось отправить запрос.');}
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
    if(verifying)return Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.mark_email_unread_outlined,size:64),const Text('Подтверждение почты'),Text('Код отправлен на $normalizedEmail. Используйте последнее письмо, проверьте папку «Спам». Код действует 30 минут.'),TextField(controller:code,enabled:!busy,autocorrect:false,decoration:const InputDecoration(labelText:'Код подтверждения'),onSubmitted:(_)=>verifyEmail()),if(error!=null)Text(error!),FilledButton(onPressed:busy?null:verifyEmail,child:const Text('Подтвердить')),TextButton(onPressed:busy?null:resend,child:const Text('Отправить повторно')),TextButton(onPressed:busy?null:()=>setState(()=>verifying=false),child:const Text('Назад'))]))))));
    return Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Center(child:NexMark()),
      const SizedBox(height:20),Text('NEXCHAT',textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight:FontWeight.w900,letterSpacing:-1.5)),
      Text(register?'Создайте аккаунт':'Войдите в аккаунт',textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodyLarge?.copyWith(color:Theme.of(context).colorScheme.onSurfaceVariant)),const SizedBox(height:28),
      TextFormField(controller:email,enabled:!busy,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Email',prefixIcon:Icon(Icons.email_outlined)),validator:(v)=>v==null||!v.contains('@')?'Введите email':null),
      if(register)...[const SizedBox(height:12),TextFormField(controller:username,enabled:!busy,decoration:const InputDecoration(labelText:'Имя пользователя',prefixIcon:Icon(Icons.person_outline)),validator:(v)=>!RegExp(r'^[a-z0-9_]{3,32}$').hasMatch((v??'').trim().toLowerCase())?'3–32 символа: a–z, 0–9, _':null)],
      const SizedBox(height:12),TextFormField(controller:password,enabled:!busy,obscureText:hidden,decoration:InputDecoration(labelText:'Пароль',prefixIcon:const Icon(Icons.lock_outline),suffixIcon:IconButton(onPressed:()=>setState(()=>hidden=!hidden),icon:Icon(hidden?Icons.visibility:Icons.visibility_off))),validator:(v)=>v==null||v.isEmpty||(register&&v.length<12)||v.length>128?'Проверьте пароль (при регистрации от 12 символов)':null,onFieldSubmitted:(_)=>submit()),
      if(!register&&cloudRequired)TextFormField(controller:cloud,obscureText:true,enabled:!busy,decoration:const InputDecoration(labelText:'Облачный пароль'),validator:(v)=>v==null||v.isEmpty?'Введите облачный пароль':null,onFieldSubmitted:(_)=>submit()),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      const SizedBox(height:20),FilledButton(onPressed:busy?null:submit,child:busy?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):Text(register?'Зарегистрироваться':'Войти')),
      if(!register)TextButton(onPressed:busy?null:()async{
        final account=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>PasswordRecovery(initialEmail:normalizedEmail,request:(path,data)=>request(path,post:true,body:data))));
        if(account!=null&&mounted)setState((){email.text=account;password.clear();cloud.clear();cloudRequired=false;error='Пароль изменён. Войдите с новым паролем.';});
      },child:const Text('Забыли пароль?')),
      if(!register)TextButton(onPressed:busy?null:resend,child:const Text('Получить код подтверждения')),
      TextButton(onPressed:busy||checkingConnection?null:checkConnection,child:Text(checkingConnection?'Проверяем подключение…':'Проверить подключение к серверу')),
      if(connectionResult!=null)Text(connectionResult!,textAlign:TextAlign.center),
      TextButton(onPressed:busy?null:()=>setState((){register=!register;cloudRequired=false;cloud.clear();error=null;}),child:Text(register?'Уже есть аккаунт? Войти':'Нет аккаунта? Регистрация'))
    ])))))));
  }
}
