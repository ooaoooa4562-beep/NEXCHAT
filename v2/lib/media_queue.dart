import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier, listEquals;
import 'attachments.dart';
import 'connection_manager.dart';
import 'multi_e2ee.dart';
import 'outbox_journal.dart';

typedef _Job = Map<String, dynamic>;

Future<List<int>> _checksum(Uint8List bytes) =>
    Isolate.run(() async => (await Sha256().hash(bytes)).bytes);

/// One upload at a time, independent of routes. Only already encrypted
/// attachments reach disk. An authenticated journal binds the exact envelope,
/// transfer ID, recipient, ciphertext hash and last confirmed part.
class MediaQueue extends ChangeNotifier {
  MediaQueue(this.multi, this.connections,
      {this.directory, this.makeClient = HttpClient.new});
  final MultiE2ee multi;
  final ConnectionManager connections;
  final Directory? directory;
  final HttpClient Function() makeClient;
  late OutboxJournal _journal;
  final _jobs = <String, _Job>{};
  final _reserved = <String>{};
  final _failed = <String>{};
  final _progress = <String, double>{};
  Future<void>? _initializing;
  HttpClient? _client;
  Timer? _retry;
  bool _closed = false, _running = false, _paused = false;
  double? progress(String chat) => _progress[chat];
  bool failed(String chat) => _failed.contains(chat);
  bool has(String chat) => _jobs.containsKey(chat) || _reserved.contains(chat);
  Future<void> start() => _initializing ??= _load().catchError((Object e) {
        _initializing = null;
        throw e;
      });
  File _file(String id) => File('${_journal.path}.$id.enc');
  Future<void> _load() async {
    _journal =
        await OutboxJournal.open(multi.core, directory: directory, media: true);
    final restored = await _journal.load();
    if (_closed) return;
    for (final job in restored) {
      final chat = job['chat'] as String;
      _jobs[chat] = job;
      _progress[chat] = 0;
    }
    if (restored.isNotEmpty) {
      notifyListeners();
      wake();
    }
  }

  Future<void> enqueue(String chat, String name, Uint8List bytes) async {
    await start();
    if (_closed || has(chat) || _jobs.length + _reserved.length >= 3)
      throw StateError('Дождитесь окончания загрузки');
    _reserved.add(chat);
    notifyListeners();
    final id = multi.newId();
    final target = _file(id);
    try {
      final rows = await multi.roster(chat);
      if (!await multi.trusted(chat, rows))
        throw StateError('Состав устройств изменился. Проверьте ключи.');
      final sealed = await PrivateAttachment.seal(name, bytes, chat);
      final envelope = await multi
          .encrypt(await sealed.file.descriptor(), chat, rows, messageId: id);
      final job = <String, dynamic>{
        'id': id,
        'chat': chat,
        'envelope': envelope,
        'offset': 0,
        'hash': await _checksum(sealed.ciphertext),
        'size': sealed.ciphertext.length
      };
      if (_closed) throw StateError('Сеанс закрыт');
      await target.writeAsBytes(sealed.ciphertext, flush: true);
      await _journal.commit([job], []);
      _jobs[chat] = job;
      _progress[chat] = 0;
    } catch (_) {
      if (await target.exists()) await target.delete();
      rethrow;
    } finally {
      _reserved.remove(chat);
      if (!_closed) notifyListeners();
    }
    wake();
  }

  void pause(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    if (paused) {
      _retry?.cancel();
      _client?.close(force: true);
    } else {
      wake();
    }
  }

  void retry(String chat) {
    _failed.remove(chat);
    notifyListeners();
    wake();
  }

  Future<void> discard(String chat) async {
    if (!_failed.contains(chat)) return;
    final job = _jobs[chat]!;
    await _remove(chat, job['id']);
    if (!_closed) notifyListeners();
  }

  Future<void> _remove(String chat, String id) async {
    await _journal.commit([], [id]);
    _jobs.remove(chat);
    _failed.remove(chat);
    _progress.remove(chat);
    try {
      await _file(id).delete();
    } on FileSystemException {/* Encrypted residue only. */}
  }

  void wake() {
    if (_closed || _paused || _running) return;
    final chat = _jobs.keys.where((c) => !_failed.contains(c)).firstOrNull;
    if (chat == null) return;
    _retry?.cancel();
    _running = true;
    unawaited(_send(chat, _jobs[chat]!));
  }

  Future<void> _send(String chat, _Job job) async {
    bool later = false;
    try {
      if (multi.device?['state'] != 'active') await multi.register('NEXCHAT');
      final id = job['id'] as String;
      final file = _file(id);
      if (await file.length() != job['size']) throw const FormatException();
      final bytes = await file.readAsBytes();
      if (!listEquals(
          await _checksum(bytes), (job['hash'] as List).cast<int>()))
        throw const FormatException();
      if (_closed || _paused) return;
      final http = _client = makeClient()
        ..connectionTimeout = const Duration(seconds: 20);
      await uploadMedia(
          http,
          Uri.parse('${multi.base}/chats/$chat/attachments'),
          multi.token,
          id,
          job['envelope'],
          bytes,
          (p) {
            if (!_closed) {
              _progress[chat] = p;
              notifyListeners();
            }
          },
          () => _closed || _paused,
          (n, t) => connections.monitor.transfer(n, t, upload: true),
          startOffset: job['offset'],
          checkpoint: (offset) async {
            job['offset'] = offset;
            await _journal.commit([job], []);
          });
      await _remove(chat, id);
    } catch (e) {
      if (!_closed && !_paused) {
        if ((e is IOException && e is! FileSystemException) ||
            e is TimeoutException) {
          later = true;
        } else {
          _failed.add(chat);
        }
      }
    } finally {
      _client?.close(force: true);
      _client = null;
      _running = false;
      if (!_closed) {
        notifyListeners();
        if (later) {
          _retry = Timer(const Duration(seconds: 30), wake);
        } else {
          wake();
        }
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _retry?.cancel();
    _client?.close(force: true);
    super.dispose();
  }
}
