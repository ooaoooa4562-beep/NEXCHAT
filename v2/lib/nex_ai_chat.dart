import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'profile_music.dart';

const nexChatModels = {
  'fast': 'GPT-OSS 20B',
  'smart': 'GPT-OSS 120B',
  'qwen': 'Qwen 3.8 27B',
};

class NexAiChat extends StatefulWidget {
  const NexAiChat({super.key, required this.api});
  final ProfileApi api;
  @override
  State<NexAiChat> createState() => _NexAiChatState();
}

class _NexAiChatState extends State<NexAiChat> {
  final input = TextEditingController();
  final client = http.Client();
  final conversations = <String, List<Map<String, String>>>{};
  String model = 'fast';
  bool configured = false, checking = true, busy = false, consent = false;
  String? error;
  List<Map<String, String>> get turns => conversations.putIfAbsent(model, () => []);

  @override
  void initState() {
    super.initState();
    check();
  }

  Future<void> check() async {
    if (mounted) setState(() { checking = true; error = null; });
    try {
      final value = await widget.api.request('/nex-ai/chat/models') as Map;
      if (mounted) setState(() => configured = value['configured'] == true);
    } catch (_) {
      if (mounted) setState(() { configured = false; error = 'Не удалось проверить доступность NEX AI.'; });
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (busy || !configured || text.isEmpty) return;
    if (utf8.encode(text).length > 12000) {
      setState(() => error = 'Слишком длинный запрос.');
      return;
    }
    if (!consent) {
      final agreed = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Облачный NEX AI'),
        content: const Text('Ваши сообщения в этом AI-чате и часть его истории будут передаваться серверу NEXCHAT и Groq. Это не E2EE-переписка. Не отправляйте пароли, личные данные и конфиденциальные сообщения. Обычные и секретные чаты не передаются.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Согласен')),
        ],
      ));
      if (!mounted || agreed != true || busy || input.text.trim() != text) return;
      consent = true;
    }
    final selected = model;
    final requestTurns = <Map<String, String>>[
      ...turns.skip(turns.length > 10 ? turns.length - 10 : 0),
      {'role': 'user', 'content': text},
    ];
    while (requestTurns.length > 1 &&
        requestTurns.fold<int>(0, (sum, m) => sum + utf8.encode(m['content']!).length) > 12000) {
      requestTurns.removeRange(0, 2);
    }
    setState(() { busy = true; error = null; });
    try {
      final response = await client.post(widget.api.uri('/nex-ai/chat'),
        headers: widget.api.headers,
        body: jsonEncode({'model': selected, 'messages': requestTurns, 'consent': true}),
      ).timeout(const Duration(seconds: 50));
      if (!mounted) return;
      if (response.statusCode == 429) {
        setState(() => error = 'Лимит бесплатной модели исчерпан или сервер занят.');
        return;
      }
      if (response.statusCode != 200) throw StateError('AI unavailable');
      final data = jsonDecode(response.body) as Map;
      final answer = data['text'];
      if (data['model'] != selected || answer is! String || answer.trim().isEmpty) {
        throw StateError('Invalid answer');
      }
      setState(() {
        final list = conversations.putIfAbsent(selected, () => []);
        list.addAll([{'role': 'user', 'content': text}, {'role': 'assistant', 'content': answer}]);
        if (list.length > 60) list.removeRange(0, list.length - 60);
        if (input.text.trim() == text) input.clear();
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Ответ недоступен. Запрос сохранён в поле ввода.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    client.close();
    input.dispose();
    conversations.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(top: false, child: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(18, 6, 10, 8), child: Row(children: [
        Expanded(child: DropdownButton<String>(
          value: model, isExpanded: true,
          items: [for (final e in nexChatModels.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
          onChanged: busy ? null : (value) {
            if (value != null) setState(() { model = value; error = null; });
          },
        )),
        IconButton(tooltip: 'Новый AI-чат', onPressed: busy ? null : () => setState(() {
          turns.clear(); input.clear(); error = null; consent = false;
        }), icon: const Icon(Icons.add_comment_outlined)),
        IconButton(tooltip: 'Проверить доступность', onPressed: checking || busy ? null : check,
          icon: const Icon(Icons.refresh)),
      ])),
      if (checking || busy) const LinearProgressIndicator(),
      Expanded(child: ListView(reverse: true, padding: const EdgeInsets.all(12), children: [
        for (final item in turns.reversed)
          Align(alignment: item['role'] == 'user' ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 600),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: item['role'] == 'user' ? colors.primaryContainer : colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item['role'] == 'user' ? 'Вы' : nexChatModels[model]!, style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                SelectableText(item['content']!),
                if (item['role'] == 'assistant') IconButton(tooltip: 'Копировать ответ',
                  onPressed: () => Clipboard.setData(ClipboardData(text: item['content']!)), icon: const Icon(Icons.copy)),
              ]),
            )),
        if (turns.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Column(children: [
          CircleAvatar(radius:32,backgroundColor:colors.primaryContainer,child:Icon(Icons.auto_awesome_rounded,size:30,color:colors.onPrimaryContainer)),
          const SizedBox(height: 12),
          Text('Чем помочь?', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(configured ? 'Выберите модель и задайте вопрос. История хранится только в памяти приложения.' :
            'Облачные модели пока не подключены. Здесь появится самостоятельный AI-чат.', textAlign: TextAlign.center),
          const SizedBox(height: 8),
          const Text('AI может ошибаться. Не отправляйте конфиденциальные данные.', textAlign: TextAlign.center),
        ])),
      ])),
      if (error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(error!, style: TextStyle(color: colors.error))),
      Padding(padding: const EdgeInsets.fromLTRB(12, 4, 8, 8), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: TextField(controller: input, enabled: configured && !busy, minLines: 1, maxLines: 3,
          maxLength: 4000, decoration: const InputDecoration(hintText: 'Спросить NEX AI', counterText: ''))),
        const SizedBox(width: 6),
        IconButton.filled(tooltip: 'Отправить запрос', onPressed: configured && !busy ? send : null, icon: const Icon(Icons.send)),
      ])),
    ]));
  }
}
