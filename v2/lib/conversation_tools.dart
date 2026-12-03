import 'package:material_ui/material_ui.dart';
import 'secure_store.dart';

class ChatDraft {
  ChatDraft(String user, String chat) : _key = 'nexchat.draft.v1.$user.$chat';
  final String _key;
  static const _store = SecureStore();

  Future<String> load() async => await _store.read(key: _key) ?? '';
  Future<void> save(String text) => text.isEmpty
      ? _store.delete(key: _key)
      : _store.write(key: _key, value: text);
}

enum HistoryView { search, saved, pinned }

class ConversationHistory extends StatefulWidget {
  const ConversationHistory({super.key, required this.view, required this.page});
  final HistoryView view;
  final Future<List<Map<String, dynamic>>> Function(String? before) page;
  @override
  State<ConversationHistory> createState() => _ConversationHistoryState();
}

class _ConversationHistoryState extends State<ConversationHistory> {
  final results = <Map<String, dynamic>>[];
  String query = '';
  String? cursor, error;
  bool busy = false, more = true;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.view != HistoryView.search) load();
  }

  Future<void> load({bool reset = false}) async {
    if (reset) {
      generation++;
      results.clear();
      cursor = null;
      more = true;
    } else if (busy || !more) {
      return;
    }
    final current = generation;
    final term = query.trim().toLowerCase();
    setState(() { busy = true; error = null; });
    try {
      // Scan one page at a time. Only matching rows are retained in search.
      while (more && mounted && current == generation) {
        final page = await widget.page(cursor);
        if (!mounted || current != generation) return;
        final matches = page.where((row) => widget.view != HistoryView.search ||
            (row['verified'] == true && row['body'].toString().toLowerCase().contains(term)));
        setState(() {
          results.addAll(matches.toList().reversed);
          more = page.length == 100;
          if (page.isNotEmpty) cursor = page.first['id'] as String;
        });
        if (matches.isNotEmpty || widget.view != HistoryView.search) break;
      }
    } catch (_) {
      if (mounted && current == generation) setState(() => error = 'Не удалось загрузить историю');
    } finally {
      if (mounted && current == generation) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(switch (widget.view) {
      HistoryView.search => 'Поиск в переписке',
      HistoryView.saved => 'Избранные сообщения',
      HistoryView.pinned => 'Закреплённые сообщения',
    })),
    body: Column(children: [
      if (widget.view == HistoryView.search)
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Поиск на этом устройстве', prefixIcon: Icon(Icons.search)),
          textInputAction: TextInputAction.search,
          onChanged: (value) => setState(() {
            query = value; generation++; busy = false; more = true; results.clear(); cursor = null; error = null;
          }),
          onSubmitted: (value) { if (value.trim().isNotEmpty) load(reset: true); },
        )),
      if (busy) const LinearProgressIndicator(),
      if (error != null) TextButton(onPressed: load, child: Text(error!)),
      if (!busy && !more && results.isEmpty) const Text('Сообщений не найдено'),
      Expanded(child: ListView.builder(
        itemCount: results.length,
        itemBuilder: (_, i) => ListTile(
          title: SelectableText(results[i]['body'].toString()),
          subtitle: Text(DateTime.parse(results[i]['created_at'] as String).toLocal().toString()),
        ),
      )),
      if (more && !busy && (widget.view != HistoryView.search || query.trim().isNotEmpty))
        TextButton(onPressed: load, child: Text(cursor == null ? 'Найти сообщения' : 'Загрузить ещё')),
    ]),
  );
}
