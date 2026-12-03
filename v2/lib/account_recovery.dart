import 'package:material_ui/material_ui.dart';

typedef AccountRequest = Future<Map<String,dynamic>> Function(String path,Map<String,dynamic> data);

class PasswordRecovery extends StatefulWidget {
  const PasswordRecovery({super.key,required this.initialEmail,required this.request});
  final String initialEmail;
  final AccountRequest request;
  @override State<PasswordRecovery> createState()=>_RecoveryState();
}
class _RecoveryState extends State<PasswordRecovery>{
  late final email=TextEditingController(text:widget.initialEmail);
  final code=TextEditingController(),password=TextEditingController();
  bool sent=false,busy=false;
  String? error;
  @override void dispose(){email.dispose();code.dispose();password.dispose();super.dispose();}
  Future<void> submit()async{
    if(busy)return;
    final account=email.text.trim().toLowerCase();
    if(account.isEmpty||!account.contains('@')){setState(()=>error='Укажите почту аккаунта');return;}
    if(sent&&(!RegExp(r'^r1_[A-Za-z0-9_-]{43}$').hasMatch(code.text.trim())||password.text.length<12)){
      setState(()=>error='Проверьте код и укажите пароль от 12 символов');return;
    }
    setState((){busy=true;error=null;});
    try{
      await widget.request(sent?'/auth/password-reset/confirm':'/auth/password-reset/request',{
        'email':account,if(sent)'token':code.text.trim(),if(sent)'new_password':password.text,
      });
      if(!mounted)return;
      if(sent){Navigator.pop(context,account);}else{setState(()=>sent=true);}
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Восстановить пароль')),
    body:ListView(padding:const EdgeInsets.all(20),children:[
      TextField(controller:email,enabled:!busy&&!sent,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Подтверждённая почта')),
      if(sent)...[const Text('Если почта подтверждена, на неё будет отправлен код. Он действует 15 минут.'),
        TextField(controller:code,autocorrect:false,decoration:const InputDecoration(labelText:'Код восстановления')),
        TextField(controller:password,obscureText:true,maxLength:128,decoration:const InputDecoration(labelText:'Новый пароль')),
        const Text('Смена пароля завершает действующие сеансы. Облачный пароль и доверенные устройства сохраняются.'),
      ],
      if(error!=null)Text(error!),FilledButton(onPressed:busy?null:submit,child:Text(sent?'Сменить пароль':'Получить код')),
    ]));
}

class DeleteMyAccount extends StatefulWidget {
  const DeleteMyAccount({super.key,required this.request,required this.cloudEnabled});
  final AccountRequest request;
  final bool cloudEnabled;
  @override State<DeleteMyAccount> createState()=>_DeleteState();
}
class _DeleteState extends State<DeleteMyAccount>{
  final password=TextEditingController(),cloud=TextEditingController(),confirm=TextEditingController();
  bool busy=false;String? error;
  @override void dispose(){password.dispose();cloud.dispose();confirm.dispose();super.dispose();}
  Future<void> remove()async{
    if(busy||confirm.text!='DELETE')return;
    setState(()=>busy=true);
    try{
      await widget.request('/auth/account/delete',{'password':password.text,'cloud_password':cloud.text,'confirmation':confirm.text});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Удалить мой аккаунт')),body:ListView(padding:const EdgeInsets.all(20),children:[
    const Text('Профиль NEXCHAT, ваши отправленные сообщения, вложения и публикации будут удалены с сервера. Все сеансы NEXCHAT завершатся. Восстановить аккаунт после этого нельзя.'),
    const Text('Подписка Google Play управляется отдельно в магазине. Заранее отмените её, чтобы остановить будущие списания. Копии файлов, сохранённые другими людьми, могут остаться у них.'),
    TextField(controller:password,obscureText:true,decoration:const InputDecoration(labelText:'Пароль аккаунта')),
    if(widget.cloudEnabled)TextField(controller:cloud,obscureText:true,decoration:const InputDecoration(labelText:'Облачный пароль')),
    TextField(controller:confirm,onChanged:(_)=>setState((){}),autocorrect:false,decoration:const InputDecoration(labelText:'Введите DELETE для подтверждения')),
    if(error!=null)Text(error!),FilledButton(onPressed:busy||confirm.text!='DELETE'?null:remove,child:const Text('Удалить аккаунт безвозвратно')),
  ]));
}
