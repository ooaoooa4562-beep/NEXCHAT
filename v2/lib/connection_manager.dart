import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'network_monitor.dart';

/// One authenticated transport per NEX account. Chat subscriptions are
/// independent of the socket lifetime; no keys or plaintext enter this layer.
class ConnectionManager {
  ConnectionManager(this.base, this.token);
  final String base, token;
  final _subscriptions = <int, ChatSubscription>{};
  WebSocket? _socket;
  int _next = 0, _epoch = 0;
  Timer? _idle;
  bool _opening = false, _disposed = false, _suspended = false;

  final monitor = NetworkMonitor();
  bool _typingSupported = false;
  bool offline = false;
  bool get saver => monitor.saver;
  void configure(
      {required bool saving,
      required bool disconnected,
      required bool routeChanged}) {
    offline = disconnected;
    monitor.saver = saving;
    if (routeChanged || offline || (saver && _subscriptions.isEmpty))
      _lost(_epoch);
    if (!offline && !_suspended && _subscriptions.isNotEmpty) warm();
    monitor.update();
  }

  /// Start the handshake while the chat list is on screen.
  void warm() {
    if (!_disposed &&
        !_suspended &&
        !offline &&
        (!saver || _subscriptions.isNotEmpty)) unawaited(_ensure());
  }

  void resume() {
    _suspended = false;
  }

  ChatSubscription subscribe(
      String chat, void Function(Map<String,dynamic>) onFrame, void Function() onLost,
      {String? resumeKeys, Map<String, String> versions = const {}, void Function(bool)? onTyping}) {
    if (_disposed) throw StateError('Connection manager closed');
    _idle?.cancel();
    final sub = ChatSubscription._(this, ++_next, chat, onFrame, onLost,
        resumeKeys, Map<String, String>.of(versions), onTyping);
    _subscriptions[sub.id] = sub;
    if (_socket != null) {
      _sendSubscription(sub);
    } else {
      unawaited(_ensure());
    }
    return sub;
  }

  void _sendSubscription(ChatSubscription sub) => _send({
        'op': 'subscribe',
        'id': sub.id,
        'chat': sub.chat,
        if (sub.resumeKeys != null && sub.versions.isNotEmpty)
          'resume': {'keys': sub.resumeKeys!, 'versions': sub.versions},
      });

  void _send(Map<String, Object> data) {
    try {
      final frame = jsonEncode(data);
      if (_socket != null) {
        _socket!.add(frame);
        monitor.sent += utf8.encode(frame).length;
      }
    } catch (_) {
      final epoch = _epoch;
      // Do not invoke callbacks before subscribe has returned its handle.
      scheduleMicrotask(() => _lost(epoch));
    }
  }

  Future<void> _ensure() async {
    if (_disposed || offline || _suspended || _opening || _socket != null)
      return;
    _opening = true;
    final epoch = ++_epoch;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('$base/ws/account');
      if (uri.scheme != 'https') throw StateError('HTTPS required');
      final pending = WebSocket.connect(uri.replace(scheme: 'wss').toString(),
          customClient: http);
      final ws =
          await pending.timeout(const Duration(seconds: 30), onTimeout: () {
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
      _send({'token': token, 'sync': 3, 'typing': true});
      final clock = Stopwatch();
      DateTime? lastProbe;
      ws.listen((event) {
        if (epoch != _epoch) return;
        try {
          final frame = jsonDecode(event as String) as Map<String, dynamic>;
          monitor.received += utf8.encode(event).length;
          if (frame['type'] == 'ready') {
            monitor.connected = true;
            _typingSupported = frame['typing'] == true;
            if (frame['probe'] == true) {
              lastProbe = DateTime.now();
              clock.start();
              _send({'op': 'ping'});
            }
            monitor.update();
            return;
          }
          if (frame['type'] == 'pong') {
            if (clock.isRunning) {
              clock.stop();
              monitor.latencyMs = clock.elapsedMilliseconds;
              monitor.update();
            }
            return;
          }
          final id = frame['subscription'];
          if (id is! int) throw const FormatException('Missing subscription');
          final sub = _subscriptions[id];
          if (sub == null) return; // A queued frame from a closed chat.
          if (frame['type'] == 'error') {
            sub.close();
            sub.onLost();
          } else if (frame['type'] == 'typing' && frame['chat'] == sub.chat) {
            sub.onTyping?.call(frame['active'] == true);
          } else if (frame['type'] == 'window' && frame['chat'] == sub.chat) {
            if (lastProbe != null &&
                !clock.isRunning &&
                DateTime.now().difference(lastProbe!) >
                    Duration(seconds: saver ? 120 : 30)) {
              lastProbe = DateTime.now();
              clock
                ..reset()
                ..start();
              _send({'op': 'ping'});
            }
            sub.onFrame(frame);
            monitor.update();
          } else {
            throw const FormatException('Invalid subscription frame');
          }
        } catch (_) {
          _lost(epoch);
        }
      },
          onDone: () => _lost(epoch),
          onError: (Object _) => _lost(epoch),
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

  void _typing(ChatSubscription sub, bool active) {
    if (_typingSupported && _socket != null && _subscriptions[sub.id] == sub) {
      _send({'op':'typing','id':sub.id,'active':active});
    }
  }

  void _unsubscribe(ChatSubscription sub) {
    if (_subscriptions.remove(sub.id) == sub) {
      _send({'op': 'unsubscribe', 'id': sub.id});
      if (_subscriptions.isEmpty) {
        final epoch=_epoch;
        if(saver){_lost(epoch);}else{
          _idle=Timer(const Duration(seconds:45),(){if(_subscriptions.isEmpty)_lost(epoch);});
        }
      }
    }
  }

  void _lost(int epoch) {
    if (epoch != _epoch) return;
    _idle?.cancel();
    _epoch++;
    _opening = false;
    _typingSupported = false;
    monitor.connected = false;
    monitor.latencyMs = null;
    monitor.update();
    final old = _socket;
    _socket = null;
    if (old != null)
      unawaited(old.close().then<void>((_) {}, onError: (Object _) {}));
    final previous = _subscriptions.values.toList();
    _subscriptions.clear();
    for (final sub in previous) {
      sub._closed = true;
      sub.onLost();
    }
  }

  /// Called on app background; the chat layer re-verifies keys on resume.
  void suspend() {
    _suspended = true;
    _lost(_epoch);
  }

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
  ChatSubscription._(this._manager, this.id, this.chat, this.onFrame,
      this.onLost, this.resumeKeys, this.versions, this.onTyping);
  final void Function(bool)? onTyping;
  void typing(bool active) { if (!_closed) _manager._typing(this,active); }
  final String? resumeKeys;
  final Map<String, String> versions;
  final ConnectionManager _manager;
  final int id;
  final String chat;
  final void Function(Map<String,dynamic>) onFrame;
  final void Function() onLost;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    _manager._unsubscribe(this);
  }
}
