part of 'telegram_account.dart';

/// The ad and its media are provided directly by the current TDLib client.
class _SponsoredCard extends StatefulWidget {
  const _SponsoredCard(
      {required super.key,
      required this.ad,
      required this.fetch,
      required this.view,
      required this.click,
      required this.report});
  final J ad;
  final Future<String?> Function(J?) fetch;
  final VoidCallback view;
  final void Function(bool media) click;
  final VoidCallback report;
  @override
  State<_SponsoredCard> createState() => _SponsoredCardState();
}

class _SponsoredCardState extends State<_SponsoredCard> {
  late final Future<List<String?>> media = load();
  bool counted = false;
  VideoPlayerController? player;
  Future<List<String?>> load() async {
    final content = obj(widget.ad['content']);
    final paths = await Future.wait([
      widget.fetch(content),
      widget.fetch(
          {'@type': 'messagePhoto', 'photo': widget.ad['sponsor']?['photo']})
    ]);
    if (mounted &&
        paths.first != null &&
        ['messageVideo', 'messageAnimation'].contains(kind(content))) {
      final c = VideoPlayerController.file(File(paths.first!));
      player = c;
      await c.initialize();
      if (mounted && kind(content) == 'messageAnimation') {
        await c.setVolume(0);
        await c.setLooping(true);
      }
    }
    return paths;
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String?>>(
      future: media,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return const Padding(
              padding: EdgeInsets.all(8),
              child:
                  Text('Не удалось загрузить спонсорское сообщение Telegram'));
        if (!snapshot.hasData) return const LinearProgressIndicator();
        final ad = widget.ad,
            content = obj(ad['content']),
            photo = snapshot.data!.first,
            avatar = snapshot.data!.last;
        final label = formatted(content?['text'] ?? content?['caption']);
        return Card(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      VisibilityDetector(
                          key: ValueKey('tg-ad-${ad['message_id']}'),
                          onVisibilityChanged: (info) {
                            if (!mounted) return;
                            if (info.visibleFraction >= 0.999 &&
                                !counted &&
                                (ModalRoute.of(context)?.isCurrent ?? false) &&
                                WidgetsBinding.instance.lifecycleState ==
                                    AppLifecycleState.resumed) {
                              counted = true;
                              widget.view();
                            }
                            if (player != null &&
                                kind(content) == 'messageAnimation') {
                              if (info.visibleFraction > 0) {
                                player!.play();
                              } else {
                                player!.pause();
                              }
                            }
                          },
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: avatar == null
                                        ? null
                                        : CircleAvatar(
                                            backgroundImage:
                                                FileImage(File(avatar))),
                                    title: Text(ad['title']),
                                    subtitle: Text(ad['is_recommended'] == true
                                        ? 'Рекомендовано Telegram'
                                        : 'Реклама · Telegram')),
                                if (photo != null)
                                  GestureDetector(
                                      onTap: () => widget.click(true),
                                      child: player == null
                                          ? Image.file(File(photo),
                                              height: 160, fit: BoxFit.contain)
                                          : AspectRatio(
                                              aspectRatio:
                                                  player!.value.aspectRatio,
                                              child: VideoPlayer(player!))),
                                if (player != null &&
                                    kind(content) == 'messageVideo')
                                  IconButton(
                                      tooltip: 'Воспроизведение',
                                      onPressed: () {
                                        if (player!.value.isPlaying) {
                                          player!.pause();
                                        } else {
                                          player!.play();
                                        }
                                      },
                                      icon: const Icon(Icons.play_arrow)),
                                if (label.isNotEmpty) Text(label),
                                for (final value in [
                                  ad['sponsor']?['info'],
                                  ad['additional_info']
                                ])
                                  if (value is String && value.isNotEmpty)
                                    Text(value),
                              ])),
                      Wrap(children: [
                        TextButton(
                            onPressed: () => widget.click(false),
                            child: Text(ad['button_text'])),
                        if (ad['can_be_reported'] == true)
                          TextButton(
                              onPressed: widget.report,
                              child: const Text('Пожаловаться'))
                      ])
                    ])));
      });
}
