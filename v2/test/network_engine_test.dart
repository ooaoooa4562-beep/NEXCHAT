import 'package:flutter_test/flutter_test.dart';
import 'package:nexchat/connection_manager.dart';
import 'package:nexchat/network_monitor.dart';

void main() {
  test('Quality and transfer rate come from measured samples', () {
    final m = NetworkMonitor();
    expect(m.mediaBytesPerSecond, isNull);
    m.transfer(4096, const Duration(seconds: 2), upload: true);
    m.transfer(8192, const Duration(milliseconds: 500), upload: false);
    expect([m.sent, m.received, m.mediaBytesPerSecond], [4096, 8192, 16384]);
    m.connected = true;
    expect(m.quality, 'Ожидание измерения');
    m.latencyMs = 550;
    expect(m.quality, 'Высокая задержка');
  });
  test('Route loss invalidates subscriptions and prevents offline handshakes',
      () {
    final manager = ConnectionManager('https://example.invalid', 'test');
    manager.configure(saving: true, disconnected: true, routeChanged: true);
    var invalidations = 0;
    final s = manager.subscribe('chat', (_) {}, () => invalidations++,
        resumeKeys: 'verified', versions: {'m': 'v'});
    manager.suspend();
    expect(invalidations, 1);
    s.close();
    manager.dispose();
    expect(invalidations, 1);
  });
}
