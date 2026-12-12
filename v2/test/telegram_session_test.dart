import 'dart:async';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/telegram_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('td-session-test');
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() async => dir.delete(recursive: true));
  test('exclusive startup includes key creation, timeout, close and reopen',
      () async {
    final first = TelegramSession.acquire(dir, 'a');
    final second = TelegramSession.acquire(dir, 'a');
    final lease = await first;
    final done = Completer<void>();
    lease.holdUntil(done.future);
    lease.abandon();
    final other = await TelegramSession.acquire(dir, 'b');
    expect(other.directory.path, isNot(lease.directory.path));
    other.abandon();
    await expectLater(
        TelegramSession.acquire(dir, 'a',
            timeout: const Duration(milliseconds: 5)),
        throwsA(isA<TimeoutException>()));
    await File('${lease.directory.path}/td.binlog').writeAsString('fixture');
    done.complete();
    final reopened = await second;
    expect(reopened.parameters(1, 'test'), equals(lease.parameters(1, 'test')));
    reopened.abandon();
    FlutterSecureStorage.setMockInitialValues({});
    await expectLater(
        TelegramSession.acquire(dir, 'a'), throwsA(isA<TelegramKeyError>()));
    expect(await File('${lease.directory.path}/td.binlog').readAsString(),
        'fixture');
  });
  test('int64 ranking excludes removed and archived chats, breaks ties by id',
      () {
    Map<String, dynamic> entry(String order, [String list = 'chatListMain']) =>
        {
          'positions': [
            {
              'order': order,
              'list': {'@type': list}
            }
          ]
        };
    final rows = {
      1: entry('9223372036854775806'),
      2: entry('9223372036854775805'),
      3: entry('0'),
      4: entry('20', 'chatListArchive'),
      5: entry('9223372036854775805')
    };
    expect(telegramOrder(rows, 'chatListMain'), [1, 5, 2]);
    expect(telegramOrder(rows, 'chatListArchive'), [4]);
  });
  test('timestamps are local and date-aware', () {
    final t = DateTime(2026, 7, 2, 0, 5);
    final seconds = t.millisecondsSinceEpoch ~/ 1000;
    expect(telegramTime(seconds, now: t), '00:05');
    expect(telegramTime(seconds, now: DateTime(2026, 7, 4)), '02.07');
    expect(telegramTime(seconds, now: DateTime(2027)), '02.07.2026');
    expect(telegramTime(null), '');
  });
}
