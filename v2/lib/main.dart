import 'package:material_ui/material_ui.dart';
import 'auth.dart';
import 'network_chat.dart';
import 'nex_style.dart';
import 'secure_store.dart';

void main() => runApp(const NexChat());

class NexChat extends StatefulWidget {
  const NexChat({super.key});
  @override
  State<NexChat> createState() => _NexChatState();
}

class _NexChatState extends State<NexChat> {
  static const store = SecureStore();
  static const key = 'nexchat.theme.mode.v1';
  ThemeMode mode = ThemeMode.system;
  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      final value = await store.read(key: key);
      if (mounted && mode == ThemeMode.system && value != null)
        setState(
            () => mode = value == 'dark' ? ThemeMode.dark : ThemeMode.light);
    } catch (_) {/* Use system brightness if storage is locked. */}
  }

  Future<void> toggle() async {
    final dark = mode == ThemeMode.dark ||
        mode == ThemeMode.system &&
            WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                Brightness.dark;
    setState(() => mode = dark ? ThemeMode.light : ThemeMode.dark);
    try {
      await store.write(key: key, value: mode.name);
    } catch (_) {/* Keep this selection for the current run. */}
  }

  late final light = nexTheme(Brightness.light),
      dark = nexTheme(Brightness.dark);
  @override
  Widget build(BuildContext context) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'NEXCHAT',
      theme: light,
      darkTheme: dark,
      themeMode: mode,
      home: AuthGate(
          builder: (profile, logout, token) => NetworkHome(
              key: ValueKey(profile['id']),
              profile: profile,
              token: token,
              logout: logout,
              toggle: toggle)));
}
