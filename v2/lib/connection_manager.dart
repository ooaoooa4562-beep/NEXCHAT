import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One authenticated transport per NEX account. Chat subscriptions are
/// independent of the socket lifetime; no keys or plaintext enter this layer.
class ConnectionManager {
  ConnectionManager(this.base, this.token);
  final String base, token;
  final _subscriptions = <int, ChatSubscription>{};
  WebSocket? _socket;
  int _next = 0, _epoch = 0;
  bool _opening = false, _disposed = false, _suspended = false;

  /// Start the handshake while the chat list is on screen.
  void warm() { if (!_disposed && !_suspended) unawaited(_ensure()); }
  void resume() { _suspended = false; }

  ChatSubscription subscribe(String chat, void Function(String) onFrame,
      void Function() onLost, {String? resumeKeys, Map<String,String> versions = const {}}) {
    if (_disposed) throw StateError('Connection manager closed');
    final sub = ChatSubscription._(this, ++_next, chat, onFrame, onLost, resumeKeys, Map<String,String>.of(versions));
    _subscriptions[sub.id] = sub;
    if (_socket != null) {
      _sendSubscription(sub);
    } else {
      unawaited(_ensure());
    }
    return sub;
  }

  void _sendSubscription(ChatSubscription sub) => _send({
    'op': 'subscribe', 'id': sub.id, 'chat': sub.chat,
    if (sub.resumeKeys != null && sub.versions.isNotEmpty)
      'resume': {'keys': sub.resumeKeys!, 'versions': sub.versions},
  });

  void _send(Map<String, Object> data) {
    try {
      _socket?.add(jsonEncode(data));
    } catch (_) {
      final epoch = _epoch;
      // Do not invoke callbacks before subscribe has returned its handle.
      scheduleMicrotask(() => _lost(epoch));
    }
  }

  Future<void> _ensure() async {
    if (_disposed || _suspended || _opening || _socket != null) return;
    _opening = true;
    final epoch = ++_epoch;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('$base/ws/account');
      if (uri.scheme != 'https') throw StateError('HTTPS required');
      final pending = WebSocket.connect(uri.replace(scheme: 'wss').toString(), customClient: http);
      final ws = await pending.timeout(const Duration(seconds: 30), onTimeout: () {
        unawaited(pending.then<void>((lateSocket) async {
          await lateSocket.close();
        }, onError: (Object _) {}));
        throw TimeoutException('WebSocket connection timed out');
      });
      if (_disposed || epoch != _epoch) {
        await ws.close();
        return;
      }
      _socket = ws;
      ws.pingInterval = const Duration(seconds: 30);
      ws.add(jsonEncode({'token': token, 'sync': 3}));
      ws.listen((event) {
        if (epoch != _epoch) return;
        try {
          final frame = jsonDecode(event as String) as Map<String, dynamic>;
          if (frame['type'] == 'ready') return;
          final id = frame['subscription'];
          if (id is! int) throw const FormatException('Missing subscription');
          final sub = _subscriptions[id];
          if (sub == null) return; // A queued frame from a closed chat.
          if (frame['type'] == 'error') {
            sub.close();
            sub.onLost();
          } else if (frame['type'] == 'window' && frame['chat'] == sub.chat) {
            sub.onFrame(event);
          } else {
            throw const FormatException('Invalid subscription frame');
          }
        } catch (_) {
          _lost(epoch);
        }
      }, onDone: () => _lost(epoch), onError: (Object _) => _lost(epoch),
          cancelOnError: true);
      for (final sub in _subscriptions.values.toList()) {
        _sendSubscription(sub);
      }
    } catch (_) {
      _lost(epoch);
    } finally {
      // The upgraded socket owns its connection; close unused HTTP resources.
      http.close();
      if (epoch == _epoch) _opening = false;
    }
  }

  void _unsubscribe(ChatSubscription sub) {
    if (_subscriptions.remove(sub.id) == sub) {
      _send({'op': 'unsubscribe', 'id': sub.id});
    }
  }

  void _lost(int epoch) {
    if (epoch != _epoch) return;
    _epoch++;
    _opening = false;
    final old = _socket;
    _socket = null;
    if (old != null) unawaited(old.close().then<void>((_) {}, onError: (Object _) {}));
    final previous = _subscriptions.values.toList();
    _subscriptions.clear();
    for (final sub in previous) {
      sub._closed = true;
      sub.onLost();
    }
  }

  /// Called on app background; the chat layer re-verifies keys on resume.
  void suspend() { _suspended = true; _lost(_epoch); }

  void dispose() {
    _disposed = true;
    // Logout must not schedule a new retry in a dying widget.
    for (final sub in _subscriptions.values) {
      sub._closed = true;
    }
    _subscriptions.clear();
    _lost(_epoch);
  }
}

class ChatSubscription {
  ChatSubscription._(this._manager, this.id, this.chat, this.onFrame, this.onLost, this.resumeKeys, this.versions);
  final String? resumeKeys;
  final Map<String,String> versions;
  final ConnectionManager _manager;
  final int id;
  final String chat;
  final void Function(String) onFrame;
  final void Function() onLost;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    _manager._unsubscribe(this);
  }
}
