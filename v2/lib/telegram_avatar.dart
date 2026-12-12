import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'telegram_native.dart';

/// TDLib owns the on-disk cache. Keep only a bounded index of small
/// photos and coalesce concurrent requests within this client.
class TelegramPhotos {
  final TelegramClient client;
  TelegramPhotos(this.client);
  final _paths = <int, String>{};
  final _pending = <int, Completer<String?>>{};
  final _queue = Queue<int>();
  int _active = 0;
  bool _closed = false;
  void dispose() {
    _closed = true;
    _queue.clear();
    _paths.clear();
    for (final c in _pending.values) {
      c.complete(null);
    }
    _pending.clear();
  }

  Future<String?> resolve(Map file) async {
    final id = file['id'];
    if (_closed || id is! int || id <= 0) return null;
    final local = file['local'];
    final cached = _paths[id] ??
        (local?['is_downloading_completed'] == true
            ? local['path'] as String?
            : null);
    if (cached != null && cached.isNotEmpty && await File(cached).exists())
      return cached;
    if (_closed) return null;
    if (_pending.containsKey(id)) return _pending[id]!.future;
    final c = Completer<String?>();
    _pending[id] = c;
    if (_queue.length >= 24)
      _pending.remove(_queue.removeFirst())?.complete(null);
    _queue.addLast(id);
    _pump();
    return c.future;
  }

  void _pump() {
    while (!_closed && _active < 3 && _queue.isNotEmpty) {
      _active++;
      unawaited(_load(_queue.removeLast()));
    }
  }

  Future<void> _load(int id) async {
    String? path;
    try {
      final data = await client.call('downloadFile', {
        'file_id': id,
        'priority': 1,
        'offset': 0,
        'limit': 0,
        'synchronous': true
      });
      final local = data['local'];
      if (!_closed &&
          local?['is_downloading_completed'] == true &&
          local['path'] is String) {
        path = local['path'];
        if (_paths.length >= 128) _paths.remove(_paths.keys.first);
        _paths[id] = path!;
      }
    } catch (_) {
      /* The initials remain visible on a cache miss while offline. */
    } finally {
      _pending.remove(id)?.complete(path);
      _active--;
      _pump();
    }
  }
}

class TelegramAvatar extends StatefulWidget {
  final TelegramPhotos? photos;
  final Map? file;
  final String name;
  final bool saved;
  const TelegramAvatar(
      {super.key,
      required this.photos,
      required this.file,
      required this.name,
      this.saved = false});
  @override
  State<TelegramAvatar> createState() => _TelegramAvatarState();
}

class _TelegramAvatarState extends State<TelegramAvatar> {
  Future<String?>? path;
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    final file = widget.file;
    path = file == null || widget.saved ? null : widget.photos?.resolve(file);
  }

  @override
  void didUpdateWidget(TelegramAvatar old) {
    super.didUpdateWidget(old);
    if (old.photos != widget.photos ||
        old.file?['id'] != widget.file?['id'] ||
        old.saved != widget.saved) load();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = CircleAvatar(
        radius: 24,
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        child: widget.saved
            ? const Icon(Icons.bookmark_rounded)
            : Text(widget.name.isEmpty
                ? '?'
                : widget.name.characters.first.toUpperCase()));
    if (path == null) return fallback;
    return FutureBuilder<String?>(
        key: ValueKey(path),
        future: path,
        builder: (_, snap) {
          final result = snap.data;
          if (result == null) return fallback;
          return ClipOval(
              child: Image.file(File(result),
                  width: 48,
                  height: 48,
                  cacheWidth: 120,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => fallback));
        });
  }
}
