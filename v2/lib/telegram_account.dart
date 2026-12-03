import 'package:material_ui/material_ui.dart';

class TelegramAccount extends StatelessWidget {
  const TelegramAccount({super.key});
  static const apiId = int.fromEnvironment('TELEGRAM_API_ID');
  static const apiHash = String.fromEnvironment('TELEGRAM_API_HASH');
  @override
  Widget build(BuildContext context) {
    final configured = apiId > 0 && apiHash.length == 32;
    return Center(child: Padding(padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.send_rounded, size: 64),
        const SizedBox(height: 16),
        Text('Telegram', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        Text(configured ? 'Параметры API доступны. Нативная TDLib ещё не подключена.'
          : 'Для сборки необходимы параметры Telegram API и нативная TDLib.',
          textAlign: TextAlign.center),
        const SizedBox(height: 12),
        const Text('Авторизация пока недоступна. Данные Telegram не передаются серверу NEXCHAT.',
          textAlign: TextAlign.center),
      ])));
  }
}
