import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nexchat/chat_appearance.dart';

void main(){
 test('old preferences fall back to existing appearance',(){
  final look=ChatLook.fromJson(null);
  expect(look.bubble(true,const Color(0xff279bd8)),const Color(0xff279bd8));
  expect(look.showAi,isTrue);
  expect(look.wallpaperOpacity,1);
 });
 test('presets round trip through stored JSON',(){
  for(final look in ChatLook.presets.values){
   expect(ChatLook.fromJson(look.toJson()).toJson(),look.toJson());
  }
 });
 test('invalid settings are bounded and never crash layout',(){
  final look=ChatLook.fromJson({'outgoing':-1,'radius':300,'fontSize':1,'spacing':-5,'wallpaperOpacity':9,'font':'unknown'});
  expect(look.outgoing,isNull);
  expect(look.radius,28);
  expect(look.fontSize,12);
  expect(look.spacing,2);
  expect(look.wallpaperOpacity,1);
  expect(look.family,isNull);
 });
 test('text contrast follows light and dark backgrounds',(){
  const look=ChatLook(outgoing:0xffffffff,incoming:0xff000000);
  expect(look.textColor(true,Colors.blue,null),Colors.black);
  expect(look.textColor(false,Colors.blue,null),Colors.white);
 });
 test('individual look edits leave original preset unchanged',(){
  final original=ChatLook.presets['Aurora']!;
  final custom=original.withValue('showAi',false).withValue('radius',5);
  expect(original.showAi,isTrue);
  expect(custom.showAi,isFalse);
  expect(custom.radius,5);
 });
}
