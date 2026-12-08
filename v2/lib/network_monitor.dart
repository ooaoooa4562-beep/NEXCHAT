import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class NetworkMonitor extends ChangeNotifier {
  String? route;
  int received = 0, sent = 0;
  int? latencyMs, mediaBytesPerSecond;
  bool saver = false, connected = false;
  void transfer(int bytes, Duration elapsed, {required bool upload}) {
    if (upload) {
      sent += bytes;
    } else {
      received += bytes;
    }
    if (elapsed.inMilliseconds > 0)
      mediaBytesPerSecond = bytes * 1000 ~/ elapsed.inMilliseconds;
  }

  void update() => notifyListeners();
  String get quality => !connected
      ? 'Нет соединения с сервером'
      : latencyMs == null
          ? 'Ожидание измерения'
          : latencyMs! <= 150
              ? 'Низкая задержка'
              : latencyMs! <= 450
                  ? 'Средняя задержка'
                  : 'Высокая задержка';
}

class NetworkPanel extends StatefulWidget {
  const NetworkPanel(this.monitor, {super.key});
  final NetworkMonitor monitor;
  @override
  State<NetworkPanel> createState() => _NetworkPanelState();
}

class _NetworkPanelState extends State<NetworkPanel>
    with WidgetsBindingObserver {
  NetworkMonitor get monitor => widget.monitor;
  final elapsed = Stopwatch()..start();
  List<int>? previous;
  int lastMs = 0;
  String? systemTraffic;
  Timer? timer;
  bool pending = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    didChangeAppLifecycleState(AppLifecycleState.resumed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    timer?.cancel();
    previous = null;
    if (state == AppLifecycleState.resumed && Platform.isAndroid) {
      sample();
      timer = Timer.periodic(const Duration(seconds: 3), (_) => sample());
    }
  }

  Future<void> sample() async {
    if (pending) return;
    pending = true;
    try {
      final values = await const MethodChannel('nexchat/traffic')
          .invokeListMethod<int>('snapshot');
      if (!mounted ||
          values == null ||
          values.length != 2 ||
          values.any((v) => v < 0)) return;
      final now = elapsed.elapsedMilliseconds, before = previous;
      String rate = '';
      if (before != null &&
          now > lastMs &&
          values[0] >= before[0] &&
          values[1] >= before[1]) {
        final inbound = (values[0] - before[0]) * 1000 / (now - lastMs) / 1024;
        final outbound = (values[1] - before[1]) * 1000 / (now - lastMs) / 1024;
        rate =
            '\n↓ ${inbound.toStringAsFixed(1)} КиБ/с · ↑ ${outbound.toStringAsFixed(1)} КиБ/с';
      }
      previous = values;
      lastMs = now;
      setState(() => systemTraffic =
          'Получено ${values[0]} Б · отправлено ${values[1]} Б$rate');
    } on PlatformException {
      /* Some Android devices omit UID counters. */
    } finally {
      pending = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Network Monitor')),
      body: ListenableBuilder(
          listenable: monitor,
          builder: (_, __) => ListView(children: [
                ListTile(
                    title:
                        Text(monitor.route ?? 'Сетевой интерфейс неизвестен'),
                    subtitle: Text(monitor.quality)),
                ListTile(
                    title: const Text('Пинг WebSocket'),
                    trailing: Text(monitor.latencyMs == null
                        ? '—'
                        : '${monitor.latencyMs} мс')),
                ListTile(
                    title: const Text('Последняя передача медиа'),
                    trailing: Text(monitor.mediaBytesPerSecond == null
                        ? '—'
                        : '${(monitor.mediaBytesPerSecond! / 1024).toStringAsFixed(1)} КиБ/с')),
                ListTile(
                    title: const Text('WebSocket и вложения за сеанс'),
                    subtitle: Text(
                        'Получено ${monitor.received} Б · отправлено ${monitor.sent} Б')),
                if (systemTraffic != null)
                  ListTile(
                      title: const Text('Трафик приложения с загрузки Android'),
                      subtitle: Text(systemTraffic!)),
                ListTile(
                    title: const Text('Энергосбережение'),
                    trailing: Text(monitor.saver ? 'Вкл.' : 'Выкл.')),
              ])));
}
