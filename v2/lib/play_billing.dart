import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase/in_app_purchase.dart';
import 'chat_preferences.dart';

class PlayBilling extends ChangeNotifier {
 final ChatPrefs prefs;
 final String base,token;
 PlayBilling(this.prefs,this.base,this.token);
 static const productId='nexus_premium';
 StreamSubscription<List<PurchaseDetails>>? subscription;
 ProductDetails? product;
 String? accountId,error;
 bool busy=false,available=false,closed=false,pending=false;
 Future<void> queue=Future.value();
 void changed(){if(!closed)notifyListeners();}
 Uri uri(String path){
  final u=Uri.parse('$base$path');
  if(u.scheme!='https')throw StateError('HTTPS required');
  return u;
 }
 Map<String,String> get headers=>{'Authorization':'Bearer $token','Content-Type':'application/json'};
 Future<void> start()async{
  if(!Platform.isAndroid||closed)return;
  subscription??=InAppPurchase.instance.purchaseStream.listen((items){
   queue=queue.then((_)async{for(final item in items){if(closed)return;await process(item);}});
  },onError:(Object _){if(!closed){pending=false;error='Ошибка Google Play';changed();}});
 }
 Future<void> load()async{
  if(closed||busy)return;
  busy=true;error=null;changed();
  try{
   final r=await http.get(uri('/premium'),headers:headers).timeout(const Duration(seconds:15));
   if(r.statusCode!=200)throw StateError('Server');
   final data=jsonDecode(r.body) as Map;
   if(closed)return;
   prefs.updatePremium(data['active']==true?DateTime.tryParse(data['until'].toString()):null);
   accountId=data['account_id'] as String?;
   available=false;product=null;
   if(!Platform.isAndroid){error='Покупка доступна в Android-версии';return;}
   if(data['billing_available']!=true){error='Оплата ещё не настроена на сервере';return;}
   if(accountId==null||!await InAppPurchase.instance.isAvailable()){error='Google Play недоступен';return;}
   final result=await InAppPurchase.instance.queryProductDetails({productId});
   if(closed)return;
   if(result.error!=null||result.productDetails.length!=1){error='Подписка пока недоступна в Google Play';return;}
   product=result.productDetails.single;available=true;
  }catch(_){if(!closed)error='Не удалось проверить доступность подписки';}
  finally{busy=false;changed();}
 }
 Future<void> buy()async{
  final offer=product,id=accountId;
  if(closed||busy||pending||!available||offer==null||id==null||prefs.premium)return;
  pending=true;error=null;changed();
  try{
   final launched=await InAppPurchase.instance.buyNonConsumable(purchaseParam:PurchaseParam(productDetails:offer,applicationUserName:id));
   if(!launched){pending=false;error='Не удалось открыть Google Play';}
  }catch(_){pending=false;error='Не удалось открыть Google Play';}
  changed();
 }
 Future<void> restore()async{
  if(closed||busy||!available)return;
  busy=true;error=null;changed();
  try{await InAppPurchase.instance.restorePurchases(applicationUserName:accountId);}
  catch(_){error='Не удалось восстановить покупку';}
  finally{busy=false;pending=false;changed();}
 }
 Future<void> process(PurchaseDetails item)async{
  if(closed||item.productID!=productId)return;
  if(item.status==PurchaseStatus.pending){pending=true;changed();return;}
  pending=false;
  if(item.status==PurchaseStatus.error){error='Покупка не завершена';changed();return;}
  if(item.status==PurchaseStatus.canceled){changed();return;}
  if(item.status!=PurchaseStatus.purchased&&item.status!=PurchaseStatus.restored)return;
  try{
   if(item.verificationData.source!='google_play')throw StateError('Wrong store');
   final r=await http.post(uri('/premium/google-play/verify'),headers:headers,body:jsonEncode({'purchase_token':item.verificationData.serverVerificationData})).timeout(const Duration(seconds:60));
   if(r.statusCode!=200)throw StateError('Verification');
   final data=jsonDecode(r.body) as Map;
   if(data['verified']!=true||data['active']!=true)throw StateError('Inactive');
   // Server already acknowledges verified purchases. The SDK may still show
   // pendingCompletePurchase from its earlier snapshot; no second ack needed.
   if(!closed){error=null;await load();}
  }catch(_){if(!closed)error='Покупка пока не подтверждена. Используйте восстановление покупок.';}
  changed();
 }
 @override void dispose(){closed=true;unawaited(subscription?.cancel()??Future<void>.value());super.dispose();}
}
