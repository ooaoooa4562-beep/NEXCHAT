import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'secure_store.dart';
import 'telegram_native.dart';

/// A reservation starts before the first async key read, and ends only after
/// TDLib emits Closed. A timeout must never let another client take over.
class TelegramSession {
  static final _owners = <String, Future<void>>{};
  final Directory directory;
  final String _key;
  final void Function() _release;
  TelegramSession._(this.directory, this._key, this._release);

  static Future<TelegramSession> acquire(Directory support, String uid,
      {Duration timeout = const Duration(seconds: 45)}) async {
    final scope = base64Url.encode(utf8.encode(uid));
    if (scope.isEmpty) throw ArgumentError('Missing Telegram scope');
    final directory = Directory('${support.path}/telegram/$scope');
    final path = directory.absolute.path;
    final waiting = Stopwatch()..start();
    while (_owners.containsKey(path)) {
      await _owners[path]!.timeout(timeout - waiting.elapsed);
    }
    final done = Completer<void>();
    _owners[path] = done.future;
    void release() {
      if (done.isCompleted) return;
      _owners.remove(path);
      done.complete();
    }

    try {
      const store = SecureStore();
      final k = 'nexchat.telegram.db.v1.$scope';
      await directory.create(recursive: true);
      var secret = await store.read(key: k);
      if (secret == null) {
        if (!await directory.list().isEmpty) throw const TelegramKeyError();
        final rng = Random.secure();
        secret = base64Encode(List<int>.generate(32, (_) => rng.nextInt(256)));
        await store.write(key: k, value: secret);
        if (await store.read(key: k) != secret) throw const TelegramKeyError();
      }
      try {
        if (base64Decode(secret).length != 32) throw const TelegramKeyError();
      } on FormatException {
        throw const TelegramKeyError();
      }
      return TelegramSession._(directory, secret, release);
    } catch (_) {
      release();
      rethrow;
    }
  }

  bool _claimed = false;
  void abandon() {
    if (_claimed) return;
    _claimed = true;
    _release();
  }

  TelegramClient open() {
    if (_claimed) throw StateError('Session already in use');
    final client = TelegramNative.instance.open();
    holdUntil(client.closed.future);
    return client;
  }

  void holdUntil(Future<void> closed) {
    if (_claimed) throw StateError('Session already in use');
    _claimed = true;
    unawaited(closed.then((_) => _release()));
  }

  Map<String, dynamic> parameters(int apiId, String apiHash) => {
        'use_test_dc': false,
        'database_directory': directory.path,
        'files_directory': '${directory.path}/files',
        'database_encryption_key': _key,
        'use_file_database': true,
        'use_chat_info_database': true,
        'use_message_database': true,
        'use_secret_chats': false,
        'api_id': apiId,
        'api_hash': apiHash,
        'system_language_code': 'ru',
        'device_model': 'NEXCHAT Android',
        'system_version': Platform.operatingSystemVersion,
        'application_version': '2.0 experimental',
      };
}

class TelegramKeyError implements Exception {
  const TelegramKeyError();
}

/// TDLib sends order as a decimal int64. Compare it once per chat per frame.
Map? telegramPosition(Map chat, String list) {
  for (final p in (chat['positions'] as List? ?? const [])) {
    if (p is Map && p['list']?['@type'] == list) return p;
  }
  return null;
}

List<int> telegramOrder(Map<int, Map<String, dynamic>> chats, String list) {
  final ranks = <int, int>{};
  chats.forEach((id, c) {
    final rank =
        int.tryParse(telegramPosition(c, list)?['order'].toString() ?? '') ?? 0;
    if (rank > 0) ranks[id] = rank;
  });
  return ranks.keys.toList()
    ..sort((a, b) {
      final byOrder = ranks[b]!.compareTo(ranks[a]!);
      return byOrder == 0 ? b.compareTo(a) : byOrder;
    });
}

String telegramTime(dynamic seconds, {DateTime? now, bool clockOnly = false}) {
  if (seconds is! int || seconds <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final local = now ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  if (clockOnly ||
      local.year == dt.year && local.month == dt.month && local.day == dt.day) {
    return '${two(dt.hour)}:${two(dt.minute)}';
  }
  return '${two(dt.day)}.${two(dt.month)}${local.year == dt.year ? '' : '.${dt.year}'}';
}
