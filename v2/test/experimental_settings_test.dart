import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/chat_preferences.dart';
import 'package:nexchat/experimental_settings.dart';
import 'package:nexchat/message_capture.dart';
import 'package:camera/camera.dart';

void main(){
 test('Experimental parameters change actual recorder config and reset when disabled',(){
  final p=ChatPrefs('test');
  p.videoResolution=1080;p.cameraResolution=720;p.videoFps=60;p.videoBitrate=2000000;
  expect(p.captureHeight,480);expect(p.captureFps,30);expect(p.captureBitrate,1200000);
  p.experimental=true;
  expect(p.captureHeight,720);expect(p.captureFps,60);expect(p.captureBitrate,2000000);
  expect(capturePreset(p.captureHeight),ResolutionPreset.high);
  expect(voiceConfig(p).sampleRate,48000);expect(voiceConfig(p).bitRate,96000);
  p.newVoice=false;
  expect(voiceConfig(p).sampleRate,44100);expect(voiceConfig(p).bitRate,64000);
  p.dispose();
 });
 testWidgets('Done action reflects unsaved changes', (tester)async{
  var calls=0;
  Future<void> show(bool blue,bool circle,bool dirty)async{
   await tester.pumpWidget(MaterialApp(home:Scaffold(appBar:AppBar(actions:[DoneAction(blue:blue,circle:circle,dirty:dirty,onPressed:()=>calls++)]))));
  }
  await show(false,true,false);
  expect(find.byTooltip('Готово'),findsNothing);
  await show(true,true,false);
  expect(tester.widget<IconButton>(find.byType(IconButton)).onPressed,isNull);
  await show(true,false,true);
  await tester.tap(find.text('Готово'));
  await tester.pumpAndSettle();
  expect(calls,1);
 });
}
