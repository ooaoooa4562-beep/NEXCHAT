import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

typedef _CreateNative = Int32 Function();
typedef _Create = int Function();
typedef _SendNative = Void Function(Int32, Pointer<Utf8>);
typedef _Send = void Function(int, Pointer<Utf8>);
typedef _ReceiveNative = Pointer<Utf8> Function(Double);
typedef _Receive = Pointer<Utf8> Function(double);

/// Official TDLib JSON ABI. One receiver for the whole process, even if
/// Flutter switches tabs or a previous account is still closing.
class TelegramNative {
  static TelegramNative? _instance;
  static TelegramNative get instance => _instance ??= TelegramNative._();
  final Map<int, TelegramClient> clients = {};
  late final _Create create;
  late final _Send send;
  late final _Receive receive;
  Timer? _timer;
  TelegramNative._() {
    if (!Platform.isAndroid) throw UnsupportedError('TDLib Android only');
    final lib = DynamicLibrary.open('libtdjson.so');
    create = lib.lookupFunction<_CreateNative, _Create>('td_create_client_id');
    send = lib.lookupFunction<_SendNative, _Send>('td_send');
    receive = lib.lookupFunction<_ReceiveNative, _Receive>('td_receive');
  }
  TelegramClient open() {
    final id = create();
    final client = TelegramClient._(this, id);
    clients[id] = client;
    _schedule(const Duration(milliseconds: 8));
    return client;
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, _poll);
  }

  void _poll() {
    var count = 0;
    for (; count < 64; count++) {
      final p = receive(0);
      if (p == nullptr) break;
      final data = jsonDecode(p.toDartString()) as Map<String, dynamic>;
      clients[data['@client_id']]?._receive(data);
    }
    if (clients.isEmpty) {
      _timer = null;
      return;
    }
    final waiting = clients.values.any((c) => c._pending.isNotEmpty);
    _schedule(Duration(
        milliseconds: count == 64
            ? 1
            : waiting || count > 0
                ? 25
                : clients.values.every((c) => c.inBackground)
                    ? 1500
                    : 450));
  }

  void write(int id, Map<String, dynamic> json) {
    final p = jsonEncode(json).toNativeUtf8();
    try {
      send(id, p);
      _schedule(const Duration(milliseconds: 2));
    } finally {
      calloc.free(p);
    }
  }
}

class TelegramClient {
  final TelegramNative native;
  final int id;
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  int _sequence = 0;
  bool closing = false, inBackground = false;
  final closed = Completer<void>();
  TelegramClient._(this.native, this.id);
  Stream<Map<String, dynamic>> get updates => _updates.stream;
  Future<Map<String, dynamic>> call(String type,
      [Map<String, dynamic> args = const {}]) async {
    if (closing) throw StateError('TDLib session closed');
    final n = ++_sequence;
    final c = Completer<Map<String, dynamic>>();
    _pending[n] = c;
    try {
      native.write(id, {'@type': type, ...args, '@extra': n});
      final media =
          type == 'downloadFile' && (args['priority'] as int? ?? 0) > 1;
      final data = await c.future.timeout(Duration(seconds: media ? 240 : 40));
      if (data['@type'] == 'error')
        throw TelegramError(data['code'] as int? ?? 0,
            data['message'] as String? ?? 'Telegram error');
      return data;
    } finally {
      _pending.remove(n);
    }
  }

  void _receive(Map<String, dynamic> data) {
    final n = data['@extra'];
    if (n is int) {
      final c = _pending.remove(n);
      if (c != null && !c.isCompleted) c.complete(data);
    }
    if (data['@type'] == 'updateAuthorizationState' &&
        data['authorization_state']?['@type'] == 'authorizationStateClosed') {
      closing = true;
      native.clients.remove(id);
      _updates.add(data);
      for (final c in _pending.values) {
        if (!c.isCompleted) c.completeError(StateError('TDLib closed'));
      }
      _pending.clear();
      if (!closed.isCompleted) closed.complete();
      unawaited(_updates.close());
    } else if (!closing) {
      _updates.add(data);
    }
  }

  void close() {
    if (closing) return;
    closing = true;
    native.write(id, {'@type': 'close'});
  }
}

class TelegramError implements Exception {
  final int code;
  final String message;
  const TelegramError(this.code, this.message);
  @override
  String toString() => 'Telegram: $message';
}
