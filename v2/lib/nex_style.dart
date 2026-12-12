import 'dart:convert';
import 'package:material_ui/material_ui.dart';

ThemeData nexTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final surface = dark ? const Color(0xff111e2b) : Colors.white;
  final ink = dark ? const Color(0xffecf5ff) : const Color(0xff12283c);
  final primary = dark ? const Color(0xff75dcd3) : const Color(0xff006c71);
  final colors = ColorScheme.fromSeed(
          seedColor: const Color(0xff017787), brightness: brightness)
      .copyWith(
          surface: surface,
          onSurface: ink,
          primary: primary,
          primaryContainer:
              dark ? const Color(0xff154449) : const Color(0xffd2f5f0),
          onPrimaryContainer:
              dark ? const Color(0xffb7fff6) : const Color(0xff06474d),
          surfaceContainerLow:
              dark ? const Color(0xff172636) : const Color(0xfff0f5f8),
          surfaceContainerHigh:
              dark ? const Color(0xff223448) : const Color(0xffe8f0f6));
  final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none);
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: surface,
    appBarTheme: AppBarThemeData(
        backgroundColor: surface,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 16,
        titleTextStyle: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -.4,
            color: ink)),
    dividerTheme: DividerThemeData(
        space: 1,
        thickness: 1,
        color: colors.outlineVariant.withValues(alpha: .5)),
    listTileTheme: ListTileThemeData(
        iconColor: primary,
        horizontalTitleGap: 14,
        titleTextStyle:
            TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: ink),
        subtitleTextStyle:
            TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: colors.surfaceContainerLow,
        border: outline,
        prefixIconColor: colors.onSurfaceVariant,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 15)),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            minimumSize: const Size(64, 48),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            textStyle:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
    chipTheme: ChipThemeData(
        showCheckmark: false,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        backgroundColor: colors.surfaceContainerLow,
        selectedColor: colors.primaryContainer),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: colors.onPrimary,
        elevation: 2),
    popupMenuTheme: PopupMenuThemeData(
        color: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
  );
}

/// Material route keeps the platform back gesture and predictive back.
class ConversationRoute extends MaterialPageRoute<void> {
  ConversationRoute({required super.builder, this.instant = false});
  final bool instant;
  @override
  Duration get transitionDuration => Duration(milliseconds: instant ? 0 : 90);
  @override
  Duration get reverseTransitionDuration =>
      Duration(milliseconds: instant ? 0 : 80);
}

class NexMark extends StatelessWidget {
  const NexMark({super.key, this.size = 68});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff00aa99), Color(0xff006387)]),
          borderRadius: BorderRadius.only(
              topLeft: Radius.circular(size * .32),
              topRight: Radius.circular(size * .32),
              bottomLeft: Radius.circular(size * .32),
              bottomRight: Radius.circular(size * .09))),
      child: Text('N',
          textScaler: TextScaler.noScaling,
          style: TextStyle(
              fontSize: size * .59,
              height: 1,
              fontWeight: FontWeight.w900,
              color: Colors.white)));
}

class NexAvatar extends StatefulWidget {
  final String name;
  final String? photo;
  final double radius;
  final bool saved;
  const NexAvatar(this.name,
      {super.key, this.photo, this.radius = 25, this.saved = false});
  @override
  State<NexAvatar> createState() => _NexAvatarState();
}

class _NexAvatarState extends State<NexAvatar> {
  ImageProvider? image;
  @override
  void initState() {
    super.initState();
    decode();
  }

  @override
  void didUpdateWidget(NexAvatar old) {
    super.didUpdateWidget(old);
    if (old.photo != widget.photo || old.radius != widget.radius) decode();
  }

  void decode() {
    image = null;
    final raw = widget.photo;
    if (raw == null || raw.isEmpty) return;
    try {
      final px = (widget.radius * 5).ceil();
      image =
          ResizeImage(MemoryImage(base64Decode(raw)), width: px, height: px);
    } on FormatException {/* Malformed photo: use initials. */}
  }

  @override
  Widget build(BuildContext context) {
    final letters = widget.name
        .split(' ')
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s.characters.first.toUpperCase())
        .join();
    const palette = [
      Color(0xff43669c),
      Color(0xff006e71),
      Color(0xff7b558b),
      Color(0xffa54e44),
      Color(0xff386b56)
    ];
    return CircleAvatar(
        radius: widget.radius,
        backgroundColor: widget.saved
            ? const Color(0xff007e80)
            : palette[widget.name.hashCode % palette.length],
        foregroundColor: Colors.white,
        foregroundImage: image,
        onForegroundImageError: image == null ? null : (_, __) {},
        child: widget.saved
            ? const Icon(Icons.bookmark_rounded)
            : Text(letters.isEmpty ? '?' : letters,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                    fontSize: widget.radius * .72,
                    fontWeight: FontWeight.w700)));
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Text(text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold)));
}
