import 'dart:convert';
import 'dart:math';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../core/aninet.dart';
import '../core/downloads.dart';
import '../core/torrents.dart';
import '../core/facts.dart';
import '../core/imdb.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/pictures.dart';
import '../core/settings.dart';
import '../core/site.dart';
import '../core/detail_cache.dart';
import '../core/streams.dart';
import '../core/soundtrack.dart';
import 'age_gate.dart';
import 'art.dart';
import 'comments.dart';
import 'pictures_strip.dart';
import 'player.dart';
import 'player_host.dart';
import 'soundtrack_ui.dart';
import 'sample_art.dart';
import 'theme.dart';
import 'trailer.dart';
import 'widgets.dart';
import '../core/tizen.dart';

class DetailScreen extends StatefulWidget {
  const DetailScreen({super.key, required this.item, this.play, this.over = false});
  final MediaItem item;

  /// Plays as soon as the video is found: this episode ([Episode.id]), or '' for where it was left. [over]:
  /// from its beginning.
  final String? play;
  final bool over;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  MediaDetail? detail;
  Soundtrack? ost;
  bool _ostAsked = false;

  void _loadOst(MediaDetail d) {
    if (_ostAsked) return;
    _ostAsked = true;
    Soundtrack.find(url, d.title.isEmpty ? widget.item.title : d.title, d.year).then((o) {
      if (mounted && o != null) setState(() => ost = o);
    });
  }

  late Pictures? pictures = Pictures.known(url);
  bool _picturesAsked = false;

  void _loadPictures(MediaDetail d) {
    if (_picturesAsked || pictures != null) return;
    _picturesAsked = true;
    Pictures.find(url, d).then((p) {
      if (mounted) setState(() => pictures = p);
    });
  }

  Facts? facts;
  final _sound = TrailerSound();
  bool _trailerOn = false;

  /// What the sites lack: the stills of the episodes and the trailer.
  void _loadFacts() {
    facts = Facts.known(url);
    Facts.find(media).then((f) {
      if (mounted && f != null) setState(() => facts = f);
    });
  }

  /// IMDb's base first: its trailers are sharp, and may be shown. Then the one the site links.
  Widget _trailer() => ListenableBuilder(
      listenable: Settings.shared,
      builder: (context, _) {
        final ids = {...?facts?.trailers, for (final p in detail?.players ?? const <PlayerTab>[]) ?Pictures.youtube(p.url)}.toList();
        if (!Settings.shared.trailer || !Trailer.supported || facts == null || ids.isEmpty) return const SizedBox();
        return Trailer(ids, sound: _sound, onShown: (v) => mounted ? setState(() => _trailerOn = v) : null);
      });

  StreamContent? content;
  Object? error;
  Object? streamError;
  bool loadingStreams = false;
  int season = 0;
  /// On a TV the remote starts on the play button, once it can be pressed.
  final _playFocus = FocusNode(debugLabel: 'play');
  bool _playFocused = false;

  @override
  void dispose() {
    _playFocus.dispose();
    _scrolled.dispose();
    _sound.dispose();
    super.dispose();
  }

  String get url => widget.item.url;

  MediaItem get media {
    final d = detail;
    final i = widget.item;
    if (d == null) return i;
    return MediaItem(
      url: i.url,
      title: d.title.isNotEmpty ? d.title : i.title,
      year: d.year.isNotEmpty ? d.year : i.year,
      poster: d.poster.isNotEmpty ? d.poster : i.poster,
      thumb: i.thumb,
      info: i.info,
      genre: d.genre.isNotEmpty ? d.genre : i.genre,
      kp: d.kp.isNotEmpty ? d.kp : i.kp,
      summary: d.summary,
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
    _loadFacts();
  }

  Future<void> _load() async {
    // A title opened before shows its saved page at once (and looks for video with its players)
    // while the fresh page loads; the fresh one replaces it, and the video search runs again only
    // when the players changed or the first search failed.
    final cached = detail ?? DetailCache.get(url);
    final saved = cached != null && cached.players.any((p) => p.source == 'rezka' && p.rezka == null)
        ? null : cached;
    setState(() {
      error = null;
      detail = saved;
    });
    if (saved != null && content == null && !loadingStreams) _loadStreams(saved);
    if (saved != null) {
      _loadOst(saved);
      _loadPictures(saved);
    }
    try {
      final d = await SiteClient.shared.detail(url, urgent: true);
      if (!mounted) return;
      final same = saved != null && _playersKey(saved) == _playersKey(d);
      setState(() => detail = d);
      if (!same || (streamError != null && !loadingStreams)) _loadStreams(d);
      _loadOst(d);
      _loadPictures(d);
    } catch (e) {
      if (mounted && saved == null) setState(() => error = e);
    }
  }

  static String _playersKey(MediaDetail d) => [for (final p in d.players) '${p.source} ${p.url} ${jsonEncode(p.rezka)}'].join('\n');

  int _streamsRun = 0;

  Future<void> _loadStreams(MediaDetail d) async {
    final run = ++_streamsRun;
    setState(() {
      loadingStreams = true;
      streamError = null;
    });
    try {
      final c = await StreamResolver.catalogue(d, film: !media.isSeries && !d.year.contains('сезон') && !url.contains('serial'));
      if (!mounted || run != _streamsRun) return;
      setState(() {
        content = c;
        final resume = _resumeEpisode;
        if (resume != null) {
          final i = c.seasons.indexWhere((s) => s.number == resume.season);
          if (i >= 0) season = i;
        }
      });
      Library.shared.refresh(media, totalEpisodes: c.movie != null ? null : c.episodes.length);
      AninetImport.settle(media, c);
      _playAsked();
    } catch (e) {
      if (mounted && run == _streamsRun) setState(() => streamError = e);
    }
    if (mounted && run == _streamsRun) setState(() => loadingStreams = false);
  }

  /// The page's age mark (0: none or not loaded yet).

  bool _asked = false;

  void _playAsked() {
    final want = widget.play;
    if (want == null || _asked) return;
    _asked = true;
    final e = want.isEmpty ? _resumeEpisode : content!.episodes.where((e) => e.id == want).firstOrNull;
    if (e == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Этой серии на сайте пока нет')));
      return;
    }
    if (widget.over) WatchHistory.shared.setWatched(media, [e], false);
    _play(e);
  }

  Future<void> _play(Episode e) async {
    final all = content!.episodes;
    PlayerHost.open(PlayerScreen(media: media, episodes: all, start: all.indexOf(e)));
  }

  Future<void> _download({Episode? initial}) async {
    if (content == null) return;
    showDownloadSheet(context, media, content!, initial: initial);
  }

  Episode? get _resumeEpisode {
    final c = content;
    if (c == null) return null;
    if (c.movie != null) return c.movie;
    final eps = c.episodes;
    final last = WatchHistory.shared.entry(url);
    if (last != null) {
      final i = eps.indexWhere((e) => e.id == last.episode.id);
      if (i >= 0) {
        final watched = WatchHistory.shared.watched(url, eps[i].id);
        return watched && i + 1 < eps.length ? eps[i + 1] : eps[i];
      }
    }
    return eps.firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final top = MediaQuery.paddingOf(context).top;
    if (error != null) {
      return Scaffold(appBar: AppBar(title: Text(widget.item.title)), body: ErrorView(error!, onRetry: _load));
    }
    final wide = wideLayout(context);
    final page = ListenableBuilder(
        listenable: Listenable.merge([WatchHistory.shared, Library.shared, DownloadCenter.shared]),
        builder: (context, _) => CustomScrollView(slivers: [
          if (wide)
            SliverToBoxAdapter(child: _wideTop(d))
          else
          SliverAppBar(
            pinned: true,
            // Taller in a big window: a wide picture was cut to a strip there.
            expandedHeight: top + max(360, min(MediaQuery.sizeOf(context).width * 9 / 16, MediaQuery.sizeOf(context).height * .55)),
            backgroundColor: AppColors.bg,
            leading: Padding(
              padding: const EdgeInsets.all(6),
              child: CircleAvatar(
                backgroundColor: Colors.black45,
                // Not for the remote on a TV: it has its own Back, and this button, pinned at the top,
                // took every Up after the page was scrolled ("Смотреть" out of reach, 20.12).
                child: ExcludeFocus(
                  excluding: Orientation2.tv,
                  child: IconButton(icon: const Icon(CupertinoIcons.chevron_back, size: 20), onPressed: () => Navigator.maybePop(context)),
                ),
              ),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(fit: StackFit.expand, children: [
                ListenableBuilder(
                  listenable: Imdb.shared,
                  builder: (_, _) {
                    final wide = Imdb.shared.wide(url), own = Cover(media, width: 1000);
                    final found = wide.isNotEmpty ? wide : pictures?.wide;
                    return NetImage.usable(found) ? NetImage(found!, missing: own, loading: SampleArt(media.title)) : own;
                  },
                ),
                _trailer(),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x66000000), Colors.transparent, Color(0xE607080C), AppColors.bg],
                      stops: [0, 0.3, 0.85, 1],
                    ),
                  ),
                ),
                Positioned(left: 16, right: 16, bottom: 12, child: _titleBlock(d)),
              ]),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, d != null && d.related.isNotEmpty ? 0 : 40),
            sliver: SliverList.list(children: [
              if (!wide) ...[
                _actions(d),
                const SizedBox(height: 10),
                _statusMenu(),
                const SizedBox(height: 12),
                _mine(),
              ],
              // Wide: its beginning stands under the title already.
              if (d != null && d.summary.isNotEmpty && (!wide || d.summary.length > _brief)) ...[
                const SizedBox(height: 18),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: Text(d.summary, style: K.body)),
              ],
              if (d != null) ...[const SizedBox(height: 14), _facts(d)],
              if (ost != null) ...[const SizedBox(height: 14), SoundtrackRow(ost!)],
              if (d == null) ...[const SizedBox(height: 18), _waiting()],
              if (content != null && content!.seasons.isNotEmpty) ..._episodes(),
              if (d != null && d.related.isNotEmpty) ...[
                const SizedBox(height: 26),
                Text('Похожее', style: K.shelf.copyWith(fontSize: 20)),
                const SizedBox(height: 10),
              ],
            ]),
          ),
          if (d != null && d.related.isNotEmpty)
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(bottom: 24), child: _related(d))),
          if (pictures != null && pictures!.shots.isNotEmpty)
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(bottom: 24), child: PicturesStrip(pictures!.shots))),
          SliverToBoxAdapter(
            child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 48), child: CommentsSection(url: url)),
          ),
        ]),
    );
    if (!wide) return Scaffold(body: page);
    return Scaffold(
      body: Stack(fit: StackFit.expand, children: [
        // The picture stays and the page goes over it, darker once it has gone up.
        ListenableBuilder(
          listenable: Listenable.merge([_scrolled, Imdb.shared]),
          builder: (_, _) => Backdrop.of(media, dim: _scrolled.value, over: _trailer()),
        ),
        NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) {
            if (n.depth == 0 && n.metrics.axis == Axis.vertical) _scrolled.value = n.metrics.pixels > 120;
            return false;
          },
          child: page,
        ),
        // A TV's remote has its own Back.
        if (!Orientation2.tv)
          Positioned(
            left: 8,
            top: top + 8,
            child: CircleAvatar(
              backgroundColor: Colors.black45,
              child: IconButton(icon: const Icon(CupertinoIcons.chevron_back, size: 20), onPressed: () => Navigator.maybePop(context)),
            ),
          ),
      ]),
    );
  }

  final _scrolled = ValueNotifier(false);

  /// About as much of a description as the four lines under the title hold.
  static const _brief = 330;

  /// The first screen of a title, as in Kinolet: its name over the picture, what it is, and what
  /// can be done with it.
  Widget _wideTop(MediaDetail? d) {
    final size = MediaQuery.sizeOf(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: max(380, size.height * .86)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(K.pad, 60, K.pad, 8),
        child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _titleBlock(d),
              if (d != null && d.summary.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(d.summary, maxLines: 4, overflow: TextOverflow.ellipsis, style: K.body.copyWith(fontSize: 17)),
              ],
            ]),
          ),
          const SizedBox(height: 22),
          _actions(d),
          const SizedBox(height: 12),
          _mine(),
        ]),
      ),
    );
  }

  /// Grey lines where the description goes while the title's page loads the first time.
  Widget _waiting() {
    Widget bar(double w) => FractionallySizedBox(
          widthFactor: w,
          alignment: Alignment.centerLeft,
          child: Container(
            height: 14,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(7)),
          ),
        );
    return Column(children: [bar(1), bar(.95), bar(.9), bar(.6)]);
  }

  Widget _related(MediaDetail d) => PosterRow(items: d.related);

  Widget _titleBlock(MediaDetail? d) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(media.title, style: K.heroFor(media.title, most: wideLayout(context) ? 74 : 44)),
        const SizedBox(height: 12),
        MetaLine(kp: media.kp, imdb: d?.imdb ?? '', words: [
          media.year,
          media.genre,
        ], marks: [
          if (d != null && d.age > 0) AgeMark(d.age),
          if (d != null && d.quality.isNotEmpty) MetaLine.mark(d.quality),
        ]),
      ]);

  Widget _facts(MediaDetail d) {
    Widget line(String k, String v) => v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '$k: ', style: const TextStyle(color: AppColors.secondary)),
                TextSpan(text: v),
              ]),
              style: const TextStyle(fontSize: 13),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          );
    // Names with their own page open everything with that person.
    Widget people(String k, String plain, List<Person> list) {
      if (list.isEmpty) return line(k, plain);
      final shown = list.take(12).toList();
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 2, children: [
          Text('$k: ', style: const TextStyle(color: AppColors.secondary, fontSize: 13)),
          for (final (i, p) in shown.indexed)
            InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SectionScreen(title: p.name, path: p.path),
              )),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text('${p.name}${i < shown.length - 1 ? ', ' : ''}',
                    style: const TextStyle(fontSize: 13, color: AppColors.accent)),
              ),
            ),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      line('Страна', d.country),
      people('Режиссёр', d.director, d.directors),
      people('В ролях', d.actors, d.cast),
    ]);
  }

  static const _remove = 'remove';

  Widget _statusMenu() {
    final s = Library.shared.status(url);
    // "Убрать" is a value of its own: a null pick is taken by PopupMenuButton for a dismissed
    // menu, so removing from the list did nothing.
    return PopupMenuButton<Object>(
      tooltip: 'Мой список',
      borderRadius: BorderRadius.circular(10),
      itemBuilder: (_) => [
        for (final v in WatchStatus.values)
          PopupMenuItem(
              value: v,
              child: Row(children: [Icon(v.icon, color: v.color, size: 20), const SizedBox(width: 10), Text(v.title)])),
        if (s != null)
          const PopupMenuItem(value: _remove, child: Text('Убрать из списка', style: TextStyle(color: Colors.redAccent))),
      ],
      onSelected: (v) => Library.shared.set(media, v is WatchStatus ? v : null),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(color: K.glass, borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: wideLayout(context) ? MainAxisSize.min : MainAxisSize.max, mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(s?.icon ?? CupertinoIcons.plus, color: s?.color ?? Colors.white, size: 20),
          const SizedBox(width: 8),
          Text(s?.title ?? (wideLayout(context) ? 'В мой список' : 'Добавить в мой список'), style: K.label.copyWith(fontWeight: FontWeight.w800)),
        ]),
      ),
    );
  }

  /// The viewer's own side of the title: their mark and how many times they watched it whole.
  Widget _mine() {
    final total = content == null
        ? Library.shared.entries[url]?.totalEpisodes ?? (media.isSeries ? 0 : 1)
        : content!.movie != null
            ? 1
            : content!.episodes.length;
    final n = WatchHistory.shared.viewings(url, total);
    return Column(crossAxisAlignment: wideLayout(context) ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
      StarRating(value: Library.shared.stars(url), onRate: (v) => Library.shared.rate(media, v)),
      if (n > 0) ...[
        const SizedBox(height: 6),
        Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(CupertinoIcons.repeat, size: 14, color: AppColors.secondary),
          const SizedBox(width: 6),
          Text(viewingsText(n), style: const TextStyle(color: AppColors.secondary, fontSize: 13)),
        ]),
      ],
    ]);
  }

  Widget _actions(MediaDetail? d) {
    final resume = _resumeEpisode;
    final pos = resume == null ? null : WatchHistory.shared.resume(url, resume.id);
    final label = loadingStreams
        ? 'Ищу видео…'
        : resume == null
            ? (detail == null ? 'Загрузка…' : 'Нет видео')
            : pos != null
                ? 'Продолжить ${resume.isMovie ? '' : '${resume.shortLabel} '}· ${formatTime(pos)}'
                : resume.isMovie
                    ? 'Смотреть'
                    : 'Смотреть ${resume.shortLabel}';
    final dl = content?.movie == null ? null : DownloadCenter.shared.item(url, content!.movie!.id);
    Widget square(Widget child, VoidCallback? onTap, {String? tooltip}) => Tooltip(
          message: tooltip ?? '',
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: K.glass, borderRadius: BorderRadius.circular(10)),
              child: Center(child: child),
            ),
          ),
        );
    if (Orientation2.tv && resume != null && !_playFocused) {
      _playFocused = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && FocusManager.instance.highlightMode == FocusHighlightMode.traditional) _playFocus.requestFocus();
      });
    }
    final wide = wideLayout(context);
    final play = SizedBox(
      height: 48,
      child: FilledButton.icon(
        focusNode: _playFocus,
        onPressed: resume == null ? null : () => _play(resume),
        icon: loadingStreams
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: K.muted))
            : const Icon(CupertinoIcons.play_fill, size: 20),
        label: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
      ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (wide) ...[Flexible(child: play), const SizedBox(width: 12), _statusMenu()] else Expanded(child: play),
        if (!Tizen.small && !url.startsWith('https://rezka.ag/')) const SizedBox(width: 8),
        if (!Tizen.small && !url.startsWith('https://rezka.ag/')) square(
          dl == null
              ? const Icon(CupertinoIcons.arrow_down_to_line)
              : dl.state == DownloadState.done
                  ? const Icon(CupertinoIcons.checkmark_circle_fill, color: Colors.greenAccent)
                  : SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(value: dl.total > 0 ? dl.progress : null, strokeWidth: 2.5)),
          content == null ? null : () => _download(),
          tooltip: 'Скачать',
        ),

        if (_trailerOn) ...[
          const SizedBox(width: 8),
          ValueListenableBuilder(
            valueListenable: _sound,
            builder: (_, on, _) => square(Icon(on ? CupertinoIcons.speaker_2_fill : CupertinoIcons.speaker_slash_fill), () => _sound.value = !on,
                tooltip: on ? 'Выключить звук трейлера' : 'Включить звук трейлера'),
          ),
        ],
      ]),
      if (streamError != null && content == null) ...[
        const SizedBox(height: 8),
        Text('$streamError',
            style: const TextStyle(color: AppColors.secondary, fontSize: 13)),
        Align(
          alignment: Alignment.centerLeft,
          // Nothing to watch: the remote stands here instead of nowhere.
          child: TextButton(autofocus: Orientation2.tv, onPressed: () => _loadStreams(d!), child: const Text('Искать ещё раз')),
        ),
      ],
    ]);
  }

  List<Widget> _episodes() {
    final seasons = content!.seasons;
    final s = seasons[season.clamp(0, seasons.length - 1)];
    final allWatched = s.episodes.every((e) => WatchHistory.shared.watched(url, e.id));
    return [
      const SizedBox(height: 24),
      Row(children: [
        Expanded(child: Text('Серии', style: K.shelf.copyWith(fontSize: 20))),
        TextButton(
          onPressed: () => WatchHistory.shared.setWatched(media, s.episodes, !allWatched),
          child: Text(allWatched ? 'Снять отметки сезона' : 'Отметить сезон'),
        ),
      ]),
      if (seasons.length > 1)
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (var i = 0; i < seasons.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
                child: ChoiceChip(
                  label: Text('${seasons[i].number} сезон'),
                  selected: i == season,
                  backgroundColor: AppColors.card,
                  onSelected: (_) => setState(() => season = i),
                ),
              ),
          ]),
        ),
      const SizedBox(height: 10),
      // Tiles: two in a row on a phone, more on a wider window.
      LayoutBuilder(builder: (context, box) {
        const gap = 14.0;
        final cols = (box.maxWidth / 230).floor().clamp(2, 6);
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: 14, children: [
          for (final e in s.episodes) SizedBox(width: w, child: _episodeTile(e)),
        ]);
      }),
    ];
  }

  /// Long press on an episode: what you can do with it, in one place.
  void _episodeMenu(Episode e) {
    final p = WatchHistory.shared.of(url, e.id);
    final watched = p?.watched ?? false;
    final dl = DownloadCenter.shared.item(url, e.id);
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (c) {
        Widget item(IconData icon, String text, VoidCallback onTap, {Color? color}) => ListTile(
              leading: Icon(icon, color: color ?? Colors.white),
              title: Text(text, style: TextStyle(color: color)),
              onTap: () {
                Navigator.pop(c);
                onTap();
              },
            );
        return SafeArea(
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(e.longLabel, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            item(CupertinoIcons.play_fill,
                p != null && !watched && p.position > 10 ? 'Продолжить с ${formatTime(p.position)}' : 'Смотреть', () => _play(e)),
            if (p != null && !watched && p.position > 10)
              item(CupertinoIcons.backward_end_fill, 'Смотреть с начала', () {
                WatchHistory.shared.setWatched(media, [e], false);
                _play(e);
              }),
            if (dl == null && content != null && !Tizen.small && !url.startsWith('https://rezka.ag/'))
              item(CupertinoIcons.arrow_down_to_line, 'Скачать', () => _download(initial: e)),
            if (dl != null && dl.state == DownloadState.done)
              item(CupertinoIcons.checkmark_circle_fill, 'Уже скачано', () {}, color: Colors.greenAccent),
            item(watched ? CupertinoIcons.eye_slash : CupertinoIcons.checkmark_circle,
                watched ? 'Снять отметку «просмотрено»' : 'Отметить просмотренной', () {
              WatchHistory.shared.setWatched(media, [e], !watched);
              setState(() {});
            }),
            if (!e.isMovie && content != null)
              item(CupertinoIcons.checkmark_seal, 'Отметить все до этой серии', () {
                final eps = content!.episodes;
                WatchHistory.shared.setWatched(media, eps.sublist(0, eps.indexOf(e) + 1), true);
                setState(() {});
              }),
            const SizedBox(height: 8),
          ])),
        );
      },
    );
  }

  /// A picture of this very episode. Some players name one and the same, the series' own, for all of them: then
  /// the still from IMDb's base. With neither, the cover as before.
  String _stillOf(Episode e) {
    final own = e.poster ?? '', still = facts?.still(e.id) ?? '';
    final shared = content!.episodes.where((x) => x.poster == e.poster).length > 1;
    return still.isNotEmpty && (shared || !NetImage.usable(own)) ? still : own;
  }

  Widget _episodeTile(Episode e) {
    final p = WatchHistory.shared.of(url, e.id);
    final watched = p?.watched ?? false;
    final dl = DownloadCenter.shared.item(url, e.id);
    final started = p != null && !watched && p.position > 10;
    final name = e.title.trim(), plain = name.isEmpty || name == e.number || name.toLowerCase().contains('сери');
    return GestureDetector(
      onSecondaryTap: () => _episodeMenu(e),
      child: TapCard(
        onTap: () => _play(e),
        onLongPress: () => _episodeMenu(e),
        builder: (context, focused) => AspectRatio(
          aspectRatio: 16 / 9,
          child: StillCard(
            art: _stillOf(e),
            fallback: media.poster,
            title: plain ? '${e.number} серия' : '${e.number}. $name',
            note: started
                ? 'остановился на ${formatTime(p.position)}'
                : watched
                    ? (p!.viewings > 1 ? 'просмотрено ${times(p.viewings)}' : 'просмотрено')
                    : e.duration > 0
                        ? formatMinutes(e.duration)
                        : '',
            part: started ? p.fraction : null,
            on: focused,
            corner: Positioned(
              right: 8,
              top: 8,
              child: Row(spacing: 6, children: [
                if (dl != null)
                  dl.state == DownloadState.done
                      ? const Icon(CupertinoIcons.arrow_down_circle_fill, color: K.screen, size: 20)
                      : SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(value: dl.total > 0 ? dl.progress : null, strokeWidth: 2)),
                if (watched) const Icon(CupertinoIcons.checkmark_circle_fill, color: K.amber, size: 20),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Choose source, voice, quality and (for series) episodes, then queue the download.
void showDownloadSheet(BuildContext context, MediaItem media, StreamContent content, {Episode? initial}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: content.movie != null ? 0.5 : 0.85,
      builder: (c, scroll) => _DownloadSheet(media: media, content: content, scroll: scroll, initial: initial),
    ),
  );
}

class _DownloadSheet extends StatefulWidget {
  const _DownloadSheet({required this.media, required this.content, required this.scroll, this.initial});
  final Episode? initial;
  final MediaItem media;
  final StreamContent content;
  final ScrollController scroll;

  @override
  State<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<_DownloadSheet> {
  late final providers = {
    for (final e in widget.content.episodes)
      for (final s in e.sources)
        if ((s.provider == Provider.collaps && (s.hls != null || s.download != null || s.dubs.isNotEmpty)) ||
            (s.provider == Provider.kinoton && s.dubs.any((d) => d.variants.any((v) => v.mp4 != null))) ||
            (s.provider == Provider.veon && s.files.isNotEmpty) ||
            (s.provider == Provider.alloha && s.dubs.isNotEmpty) ||
            (s.provider == Provider.torrent && !s.missing))
          s.provider
  }.toList();

  /// Every player, always in this order: one that can't download this title stays, with why.
  static const _all = [Provider.collaps, Provider.alloha, Provider.kinoton, Provider.veon, Provider.torrent];

  String? _why(Provider p) {
    if (providers.contains(p)) return null;
    if (p == Provider.torrent) return 'TORRENT на этом устройстве пока не работает, скоро добавлю.';
    final onSite = widget.content.episodes.any((e) => e.sources.any((s) => s.provider == p && s.embed.isNotEmpty));
    return onSite ? '${p.title} не даёт скачать это видео.' : 'У этого фильма на сайте нет ${p.title}.';
  }

  /// ACDN tells its qualities only when an episode is asked for; the one picked or the next below.
  static const _acdnHeights = [1080, 720, 480, 360];

  /// CCDN's and VEON's qualities, read from their own lists for the first episode chosen (by its
  /// link; null while they are being asked for).
  final _read = <String, List<int>?>{};

  void _readHeights(EpisodeSource s) {
    final key = s.hls ?? s.files.firstOrNull;
    if (key == null || _read.containsKey(key)) return;
    _read[key] = null;
    final Future<List<int>> asked = s.provider == Provider.veon
        ? VeonClient.probeAll(s.files).then((_) => VeonClient.qualities(s.files))
        : HLS.qualities(s.hls!, s.provider).then((q) => [for (final x in q) x.height]);
    asked.then((h) {
      if (mounted) setState(() => _read[key] = h);
    }, onError: (_) {
      if (mounted) setState(() => _read[key] = const []);
    });
  }

  /// The chosen episodes that [provider] has (all of them while none is chosen).
  List<EpisodeSource> get _sources {
    final all = widget.content.episodes;
    final eps = selected.isEmpty ? all : all.where((e) => selected.contains(e.id));
    return [
      for (final e in eps)
        for (final s in e.sources)
          if (s.provider == provider && !s.placeholder) s
    ];
  }

  static String _voice(String name) => name.split(' · ').first;
  static List<String> _voicesOf(EpisodeSource s) => s.dubs.isEmpty ? [for (final n in s.audioNames) if (n.trim().toLowerCase() != 'delete') n] : [for (final d in s.dubs) d.name];

  /// The voices of the chosen episodes and how many of them have each. They were taken from the
  /// title's first episode: another one's own voice wasn't offered, or a missing one failed later.
  Map<String, int> _voices(List<EpisodeSource> from) {
    final shown = <String, String>{}, count = <String, int>{};
    for (final s in from) {
      final here = <String, String>{};
      for (final n in _voicesOf(s)) {
        // One voice twice in one episode ("WEB-DL" and "TS"): both are offered.
        here[here.containsKey(_voice(n)) ? n : _voice(n)] = n;
      }
      here.forEach((k, n) {
        shown.putIfAbsent(k, () => n);
        count[k] = (count[k] ?? 0) + 1;
      });
    }
    return {for (final k in shown.keys) shown[k]!: count[k]!};
  }
  /// Where the same title downloads as fast as the network goes, unlike from ACDN.
  List<String> get _faster => [
        for (final p in const [Provider.kinoton, Provider.collaps, Provider.torrent]) if (providers.contains(p)) p.title,
      ];

  late Provider? provider = providers.contains(Provider.kinoton) ? Provider.kinoton : providers.firstOrNull;
  /// The voice picked; until then the one this title was last watched in, else the first.
  String? voice;
  int? height;
  final selected = <String>{};

  /// The qualities torrent releases come in, for the season shown (found when TORRENT is picked).
  List<int>? torrentHeights;
  /// The dubs those releases have (0 in [torrentDub]: any).
  List<String> torrentDubs = const [];
  int torrentDub = 0;
  int? torrentSeason;
  String? torrentError;

  void _findTorrent(int sn) {
    torrentSeason = sn;
    torrentHeights = null;
    torrentDubs = const [];
    torrentDub = 0;
    torrentError = null;
    TorrentAuto.findQualities(widget.media, sn).then((qs) {
      if (!mounted || torrentSeason != sn) return;
      setState(() {
        torrentHeights = qs;
        torrentDubs = TorrentAuto.dubs(widget.media, sn);
        if (height == null || !qs.contains(height)) height = qs.where((h) => h <= 1080).firstOrNull ?? qs.firstOrNull;
      });
    }, onError: (Object e) {
      if (mounted && torrentSeason == sn) setState(() => torrentError = '$e'.replaceAll('Exception: ', ''));
    });
  }
  int season = 0;

  /// One episode in the sheet: a tile with its number, lit when chosen.
  Widget _episodeChip(Episode e) {
    final on = selected.contains(e.id);
    final have = DownloadCenter.shared.item(widget.media.url, e.id) != null;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => on ? selected.remove(e.id) : selected.add(e.id)),
      child: Container(
        width: 56,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? AppColors.accent : Colors.white10,
          border: Border.all(color: have ? Colors.greenAccent : Colors.transparent, width: 1.5),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(e.number, style: TextStyle(fontWeight: FontWeight.w700, color: on ? K.ink : K.screen)),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.content.movie != null) selected.add(widget.content.movie!.id);
    final first = widget.initial;
    if (first != null) {
      selected.add(first.id);
      final i = widget.content.seasons.indexWhere((s) => s.number == first.season);
      if (i >= 0) season = i;
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = provider == Provider.torrent ? const <EpisodeSource>[] : _sources;
    final voices = _voices(from);
    final names = voices.keys.toList();
    final last = Settings.shared.choiceFor(widget.media.url)?.dub;
    final name = names.contains(voice)
        ? voice
        : names.where((n) => n == last).firstOrNull ?? names.where((n) => voice != null && _voice(n) == _voice(voice!)).firstOrNull ?? names.firstOrNull;
    // The first chosen episode that has the voice tells the qualities.
    final s = from.where((s) => name == null || _voicesOf(s).any((n) => _voice(n) == _voice(name))).firstOrNull;
    final d = s?.dubs.where((d) => d.name == name).firstOrNull ??
        s?.dubs.where((d) => name != null && _voice(d.name) == _voice(name)).firstOrNull;
    final reads = s != null && (provider == Provider.veon || provider == Provider.collaps && s.dubs.isEmpty);
    if (reads) _readHeights(s);
    final asking = reads && _read.containsKey(s.hls ?? s.files.firstOrNull) && _read[s.hls ?? s.files.firstOrNull] == null;
    final seasonsAll = widget.content.seasons;
    if (provider == Provider.torrent && providers.contains(Provider.torrent)) {
      final sn = seasonsAll.isEmpty ? 0 : seasonsAll[season.clamp(0, seasonsAll.length - 1)].number;
      if (torrentSeason != sn) _findTorrent(sn);
    }
    final heights = provider == Provider.torrent
        ? (torrentHeights ?? const <int>[])
        : reads
        ? (_read[s.hls ?? s.files.firstOrNull] ?? const <int>[])
        : provider == Provider.alloha
        ? [if (d?.uhd ?? false) 2160, ..._acdnHeights]
        : provider == Provider.collaps
        ? HdvbClient.heights
        : [for (final v in d?.variants ?? const <StreamVariant>[]) if (v.mp4 != null) v.height];
    if (heights.isNotEmpty && !heights.contains(height)) {
      height = heights.where((h) => h <= (height ?? 1080)).firstOrNull ?? heights.last;
    }
    final seasons = widget.content.seasons;
    return ListView(controller: widget.scroll, padding: const EdgeInsets.all(16), children: [
      Text('Скачать «${widget.media.title}»', style: K.headline.copyWith(fontSize: 26)),
      const SizedBox(height: 14),
      ...[
        const Text('Источник', style: TextStyle(color: AppColors.secondary)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final p in _all)
            ChoiceChip(
              label: Text(p.title, style: providers.contains(p) ? null : const TextStyle(color: AppColors.secondary)),
              selected: p == provider,
              onSelected: (_) => setState(() {
                provider = p;
                height = null;
              }),
            ),
        ]),
        if (provider != null && _why(provider!) != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_why(provider!)!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 13)),
          ),
        if (names.length > 1 || names.length == 1 && voices[name]! < from.length) ...[
          const SizedBox(height: 14),
          const Text('Озвучка', style: TextStyle(color: AppColors.secondary)),
          DropdownButton<String>(
            isExpanded: true,
            value: name,
            items: [
              for (final n in names)
                DropdownMenuItem(
                  value: n,
                  child: Text(voices[n]! < from.length ? '$n (${voices[n]} из ${from.length} серий)' : n, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => voice = v),
          ),
        ],
        if (provider == Provider.torrent && torrentDubs.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Озвучка', style: TextStyle(color: AppColors.secondary)),
          DropdownButton<int>(
            isExpanded: true,
            value: torrentDub.clamp(0, torrentDubs.length),
            items: [
              const DropdownMenuItem(value: 0, child: Text('Любая (где больше раздающих)')),
              for (var i = 0; i < torrentDubs.length; i++) DropdownMenuItem(value: i + 1, child: Text(torrentDubs[i])),
            ],
            onChanged: (v) => setState(() => torrentDub = v ?? 0),
          ),
        ],
        if (heights.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Качество', style: TextStyle(color: AppColors.secondary)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final h in heights)
              ChoiceChip(
                label: Text(h >= 2160 ? '4K' : '${h}p'),
                selected: h == height,
                onSelected: (_) => setState(() => height = h),
              ),
          ]),
        ],
        if (asking)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Узнаю, какие есть качества…', style: TextStyle(color: AppColors.secondary, fontSize: 12)),
          ),
        if (provider == Provider.collaps && reads && !asking)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('1080p CCDN отдаёт только для просмотра, скачать можно до 720p.',
                style: TextStyle(color: AppColors.secondary, fontSize: 12)),
          ),
        if (provider == Provider.torrent && providers.contains(Provider.torrent))
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Раздача найдётся сама, в выбранном качестве и с выбранной озвучкой, если такая есть; в файле все её озвучки. Качает сам торрент, со всех раздающих сразу.',
                style: TextStyle(color: AppColors.secondary, fontSize: 12)),
          ),
        if (provider == Provider.torrent && providers.contains(Provider.torrent) && torrentHeights == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(torrentError ?? 'Ищу раздачи…', style: const TextStyle(color: AppColors.secondary, fontSize: 12)),
          ),
        if (provider == Provider.alloha && providers.contains(Provider.alloha))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
                'Если у серии нет такого качества, ACDN даст ближайшее ниже. Качает он со скоростью просмотра: фильм на два часа займёт около двух часов.${_faster.isEmpty ? '' : ' Быстрее: ${_faster.join(', ')}.'}',
                style: const TextStyle(color: AppColors.secondary, fontSize: 12)),
          ),
        if (seasons.isNotEmpty) ...[
          const SizedBox(height: 16),
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (var i = 0; i < seasons.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('${seasons[i].number} сезон'),
                    selected: i == season,
                    onSelected: (_) => setState(() => season = i),
                  ),
                ),
            ]),
          ),
          if (seasons.length > 1)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Все сезоны (${widget.content.episodes.length} серий)'),
              value: widget.content.episodes.every((e) => selected.contains(e.id)),
              onChanged: (v) => setState(() {
                for (final e in widget.content.episodes) {
                  v == true ? selected.add(e.id) : selected.remove(e.id);
                }
              }),
            ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Весь ${seasons[season].number} сезон (${seasons[season].episodes.length})'),
            value: seasons[season].episodes.every((e) => selected.contains(e.id)),
            onChanged: (v) => setState(() {
              for (final e in seasons[season].episodes) {
                v == true ? selected.add(e.id) : selected.remove(e.id);
              }
            }),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in seasons[season].episodes)
              _episodeChip(e),
          ]),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Зелёным отмечено то, что уже скачано или скачивается.',
                style: TextStyle(color: AppColors.secondary, fontSize: 12)),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: selected.isEmpty || provider == null || _why(provider!) != null
              ? null
              : () {
                  final added = DownloadCenter.shared.enqueue(
                    widget.media,
                    widget.content.episodes.where((e) => selected.contains(e.id)).toList(),
                    provider: provider!,
                    dubName: provider == Provider.torrent
                        ? (torrentDub > 0 && torrentDub <= torrentDubs.length ? torrentDubs[torrentDub - 1] : null)
                        : name,
                    height: heights.isEmpty ? null : height,
                  );
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(added == 0
                          ? (selected.length == 1 ? 'Это уже в загрузках' : 'Всё это уже в загрузках')
                          : added < selected.length
                              ? 'Добавлено в загрузки: $added, остальное там уже есть'
                              : 'Добавлено в загрузки: $added')));
                },
          child: Text(selected.length > 1 ? 'Скачать ${selected.length} серий' : 'Скачать'),
        ),
      ],
    ]);
  }
}
