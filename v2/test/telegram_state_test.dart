import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/telegram_account.dart';

void main() {
  test(
      'Telegram distinguishes server acceptance, remote reads and failed local sends',
      () {
    final sent = {'id': 20, 'is_outgoing': true};
    expect(telegramDelivery(sent, 19), 'Отправлено в Telegram');
    expect(telegramDelivery(sent, 20), 'Прочитано');
    expect(telegramDelivery({...sent, 'is_outgoing': false}, 20), isNull);
    expect(
        telegramDelivery({
          ...sent,
          'sending_state': {'@type': 'messageSendingStateFailed'}
        }, 30),
        'Ошибка отправки');
    expect(
        telegramDelivery({
          ...sent,
          'sending_state': {'@type': 'messageSendingStatePending'}
        }, 30),
        'Отправляется');
  });
}
