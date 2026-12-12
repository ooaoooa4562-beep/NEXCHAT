import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Serialize access because the Windows backend updates one encrypted map.
class SecureStore {
  const SecureStore();
  static const _backend = FlutterSecureStorage();
  static Future<void>? _pending;

  Future<T> _run<T>(Future<T> Function() operation) {
    final result = (_pending??Future<void>.value()).then((_) => operation());
    final tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    _pending=tail;
    tail.whenComplete((){if(identical(_pending,tail))_pending=null;});
    return result;
  }

  Future<String?> read({required String key}) =>
      _run(() => _backend.read(key: key));

  Future<void> write({required String key, required String value}) =>
      _run(() => _backend.write(key: key, value: value));

  Future<void> deletePrefix(String prefix) => _run(() async {
    for(final key in (await _backend.readAll()).keys.where((key)=>key.startsWith(prefix))){
      await _backend.delete(key:key);
    }
  });

  Future<void> delete({required String key}) =>
      _run(() => _backend.delete(key: key));
}
