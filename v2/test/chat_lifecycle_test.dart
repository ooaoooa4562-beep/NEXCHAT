import 'dart:async';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nexchat/chat_outbox.dart';
import 'package:nexchat/chat_preferences.dart';
import 'package:nexchat/e2ee.dart';
import 'package:nexchat/multi_e2ee.dart';
import 'package:nexchat/network_chat.dart';

class _Offline extends MultiE2ee {
  _Offline() : super(NexE2ee('test-user'), 'https://localhost', 'test');
  final gate = Completer<Map<String, dynamic>>();
  @override
  Future<Map<String, dynamic>> register(String label) => gate.future;
}

class _Queue extends ChatOutbox {
  _Queue(super.multi);
  bool get listening => hasListeners;
}

class _Prefs extends ChatPrefs {
  _Prefs() : super('test-user');
  bool get listening => hasListeners;
}

void main() {
  testWidgets(
      'Warm history renders before TLS response, releases listeners on 20 reopens and never previews secret chats',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(350, 760);
    addTearDown(tester.view.reset);
    final account = _Offline(), prefs = _Prefs(), queue = _Queue(account);
    final cache = queue.historyCache('chat');
    await cache.save('pin', [
      for (var i = 0; i < 40; i++)
        <String, dynamic>{
          'id': 'm$i',
          'verified': true,
          'expires_at': null,
          'sender_id': i.isEven ? 'peer' : 'test-user',
          'created_at': '2026-12-10T14:00:00Z',
          'body': 'Сообщение $i'
        }
    ]);
    final active = ValueNotifier<int?>(null);
    await tester.pumpWidget(MaterialApp(
        home: ValueListenableBuilder<int?>(
            valueListenable: active,
            builder: (_, index, __) {
              if (index == null) return const SizedBox.shrink();
              return LiveChat(
                  key: ValueKey(index),
                  outbox: queue,
                  multi: account,
                  prefs: prefs,
                  chat: {
                    'id': 'chat',
                    'title': 'Тестовый контакт',
                    'secret': index < 0
                  },
                  token: 'test',
                  uid: account.uid);
            })));
    final open = <int>[], exit = <int>[];
    for (var i = 0; i < 20; i++) {
      final timer = Stopwatch()..start();
      active.value = i;
      await tester.pump();
      open.add(timer.elapsedMicroseconds);
      expect(find.text('Сообщение 39'), findsOneWidget);
      expect(find.text('Сообщение 0'), findsNothing);
      expect(queue.listening && prefs.listening, isTrue);
      timer.reset();
      active.value = null;
      await tester.pump();
      exit.add(timer.elapsedMicroseconds);
      expect(queue.listening || prefs.listening, isFalse);
      expect(queue.acknowledgements.hasListener, isFalse);
    }
    active.value = -1;
    await tester.pump();
    expect(find.text('Сообщение 39'), findsNothing);
    active.value = null;
    await tester.pump();
    account.gate.complete({'state': 'revoked'});
    await tester.pump();
    expect(tester.takeException(), isNull);
    active.dispose();
    queue.dispose();
    prefs.dispose();
    final cold = open.first;
    open.removeAt(0);
    exit.removeAt(0);
    open.sort();
    exit.sort();
    debugPrint(
        'Widget wall µs, first $cold, median warm ${open[9]}, median detach ${exit[9]}');
  });
}
