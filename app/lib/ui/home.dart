import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/imdb.dart';
import '../core/facts.dart';
import '../core/library.dart';
import '../core/detail_cache.dart';
import '../core/models.dart';
import '../core/new_episodes.dart';
import '../core/pictures.dart';
import '../core/posters.dart';
import '../core/premium.dart';
import '../core/site.dart';
import '../core/suggest.dart';
import '../core/today.dart';
import 'library_screen.dart';
import 'art.dart';
import 'episodes_screen.dart';
import 'evening_screen.dart';
import 'night_screen.dart';
import 'stats_screen.dart';
import 'theme.dart';
import 'today_screen.dart';
import 'tv_home.dart';
import 'widgets.dart';

class _Row {
  _Row(this.title, this.path);
  final String title, path;
  List<MediaItem> items = [];

  /// How far the site's pages are read. A shelf goes on to [most] titles, "Показать все" has the rest.
  int page = 1;
  bool more = true, reading = false;
  static const most = 100;
  bool get open => more && items.isNotEmpty && items.length < most;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<MediaItem> carousel = [];
  final newest = _Row('Новинки на сайте', '/');
  List<MediaItem> get latest => newest.items;
  final rows = [for (final row in SiteClient.provider.rows) _Row(row.name, row.path)];
  /// The viewer's own shelves, and the titles put before the site's own at the top.
  final own = Suggestions();
  List<MediaItem> _first = [];
  Timer? _choice;
  bool loading = false;
  Object? error;
  /// Tries again by itself while something on the screen stayed empty (no internet yet, a VPN
  /// switched on a moment later, a slow check): a TV remote has no pull to refresh.
  Timer? _again;
  int _tries = 0;

  @override
  void initState() {
    super.initState();
    _restore();
    own.restore();
    _choose(first: true);
    WatchHistory.shared.addListener(_changed);
    Library.shared.addListener(_changed);
    Premium.shared.addListener(_premium);
    NewEpisodes.shared.addListener(_premium);
    NewFilms.shared.addListener(_premium);
    _load();
  }

  @override
  void dispose() {
    WatchHistory.shared.removeListener(_changed);
    Library.shared.removeListener(_changed);
    Premium.shared.removeListener(_premium);
    NewEpisodes.shared.removeListener(_premium);
    NewFilms.shared.removeListener(_premium);
    _choice?.cancel();
    _again?.cancel();
    super.dispose();
  }

  List<MediaItem> get _loaded => [for (final r in rows) ...r.items, ...latest, ...carousel];

  /// [force]: there is more to choose from. [first]: also what stands at the top. Otherwise that stays: it may be in hand right now.
  void _choose({bool first = false, bool force = false}) {
    if (!own.choose(_loaded, force: first || force) || !first) return;
    final site = {for (final m in carousel) m.url};
    _first = [for (final m in own.newFilms) if (!site.contains(m.url) && m.summary.isNotEmpty) m].take(3).toList();
  }

  /// The list, a mark or the history changed: chosen again a moment later, and not more often than
  /// that while a film plays (it reports every second).
  void _changed() => _choice ??= Timer(const Duration(seconds: 3), () {
        _choice = null;
        if (mounted) setState(_choose);
      });

  List<MediaItem> get _top => [for (final m in [..._first, ...carousel]) if (!Premium.shared.hide || Premium.shared.paid(m.url) != true) m];

  void _premium() => mounted ? setState(() {}) : null;

  void _restore() {
    final j = DiskStore.load(SiteClient.provider.cacheKey('home_flutter'));
    if (j is! Map) return;
    List<MediaItem> list(Object? v) =>
        v is List ? v.whereType<Map>().map((m) => MediaItem.fromJson(m.cast<String, dynamic>())).toList() : [];
    carousel = list(j['carousel']);
    newest.items = list(j['latest']);
    for (final r in rows) {
      r.items = list((j['rows'] as Map?)?[r.path]);
    }
  }

  Future<void> _load({bool force = false, bool quiet = false}) async {
    if (loading) return;
    _again?.cancel();
    setState(() {
      loading = true;
      error = null;
    });
    final maxAge = force ? Duration.zero : const Duration(minutes: 15);
    var empty = false;
    await Future.wait([
      () async {
        try {
          final p = await SiteClient.shared.page('${SiteClient.base}/', maxAge: maxAge, quiet: quiet);
          if (!mounted) return;
          setState(() {
            // Came empty: what is shown stays, and it is loaded again soon.
            if (p.carousel.isNotEmpty) carousel = p.carousel;
            _firstPage(newest, p, force);
            empty |= p.cards.isEmpty;
          });
        } catch (e) {
          if (latest.isEmpty && mounted) setState(() => error = e);
        }
      }(),
      for (final r in rows)
        () async {
          try {
            final p = await SiteClient.shared.page('${SiteClient.base}${r.path}', maxAge: maxAge, quiet: quiet);
            empty |= p.cards.isEmpty;
            if (mounted) setState(() => _firstPage(r, p, force));
          } catch (_) {}
        }(),
    ]);
    if (!mounted) return;
    setState(() {
      loading = false;
      _choose(first: true);
    });
    if (empty || latest.isEmpty || rows.any((r) => r.items.isEmpty)) {
      // 5, 10, 20, 40 s, then every minute; quiet, so no "not a robot" window pops up each time.
      final wait = Duration(seconds: _tries < 4 ? 5 << _tries : 60);
      _tries++;
      _again = Timer(wait, () {
        // Only what is missing: the pages that came are kept.
        if (mounted) _load(quiet: true);
      });
    } else {
      _tries = 0;
    }
    DiskStore.save(SiteClient.provider.cacheKey('home_flutter'), {
      'carousel': carousel.map((e) => e.toJson()).toList(),
      'latest': latest.map((e) => e.toJson()).toList(),
      'rows': {for (final r in rows) r.path: r.items.map((e) => e.toJson()).toList()},
    });
    // The site lists only small covers; the big pictures at the top get the sharp ones from their
    // title pages, in the background once the screen is loaded.
    unawaited(Future.delayed(const Duration(seconds: 2), () async {
      await Posters.fetch(_top, (url) => SiteClient.shared.detail(url, quiet: true));
      await _stills();
      await NewEpisodes.shared.read();
      if (await own.read() && mounted) setState(() => _choose(first: _first.isEmpty, force: true));
      for (final read in [NewFilms.shared.read, if (!Chart.shared.fresh) Chart.shared.read]) {
        try {
          await read();
        } catch (_) {
          // Asked again when its page is opened.
        }
      }
    }));
  }

  /// A shelf's first page came. One already read further stays as it is: the remote may be on it.
  void _firstPage(_Row r, PageData p, bool force) {
    if (p.cards.isEmpty || (r.page > 1 && !force)) return;
    r
      ..items = p.cards
      ..page = 1
      ..more = p.next;
  }

  /// The next page of a shelf, when the end of what it has comes near.
  Future<void> _readOn(_Row r) async {
    if (r.reading || !r.open) return;
    r.reading = true;
    try {
      final had = r.items.length;
      // A page may hold nothing new: titles move down the site's list while it is read.
      while (r.items.length == had && r.more) {
        final p = await SiteClient.shared.page(SiteClient.provider.category(r.path, r.page + 1));
        final seen = {for (final m in r.items) m.url};
        r
          ..page += 1
          ..more = p.next && p.cards.isNotEmpty
          ..items = [...r.items, for (final m in p.cards) if (seen.add(m.url)) m];
      }
      if (mounted) setState(() {});
    } catch (_) {
      // Asked again on the remote's next step.
    } finally {
      r.reading = false;
    }
  }

  /// A row of posters that reads on when its end comes near, or is in sight from the start.
  Widget _endless(_Row r) {
    bool near(ScrollMetrics m) {
      if (m.axis == Axis.horizontal && m.extentAfter < 600) _readOn(r);
      return false;
    }

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => near(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => near(n.metrics),
        child: PosterRow(items: r.items, loading: loading),
      ),
    );
  }

  /// Wide pictures for the titles at the top, where the screen is wide: an upright cover covers
  /// only a part of it. From the title pages just read, one at a time.
  Future<void> _stills() async {
    if (!mounted || !wideLayout(context)) return;
    for (final m in _top.take(12).toList()) {
      final d = DetailCache.get(m.url);
      if (d == null || Pictures.known(m.url) != null) continue;
      await Pictures.find(m.url, d);
      if (!mounted) return;
      setState(() {});
    }
  }

  void _go(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  List<Door> get _doors {
    final unseen = NewEpisodes.shared.unseen().length, now = DateTime.now();
    final sheet = NewFilms.shared.days.firstOrNull;
    final today = sheet != null && dayKey(sheet.$1) == dayKey(now) ? sheet.$2.length : 0;
    return [
      if (NewEpisodes.candidates.isNotEmpty)
        Door('Новые серии', unseen == 0 ? 'Неделя твоих сериалов' : 'Вышли и ещё не просмотрены', unseen == 0 ? '+' : '+$unseen',
            () => _go(const EpisodesScreen())),
      Door('Сегодня в Kinolet', today == 0 ? 'Новые фильмы по дням' : 'Новых фильмов: $today', '${now.day}', () => _go(const TodayScreen())),
      Door('Сейчас смотрят', 'Десять популярных', '10', () => _go(const ChartScreen())),
      Door('Киновечер', 'Выбрать фильм с друзьями', '7', openNight),
      Door('Что посмотреть?', 'Пять фильмов под настроение', '5', () => openEvening(context)),
      Door('Твоё кино', 'Часы, привычки и билеты', '$_hours', () => _go(const StatsScreen())),
    ];
  }

  int get _hours => (WatchHistory.shared.watchedSeconds() / 3600).round();

  /// The title left last, when that was not long ago.
  WatchEntry? _resume(List<WatchEntry> h) =>
      h.isNotEmpty && nowRef() - h.first.updated < 30 * 86400 && (h.first.progress <= .92 || NewEpisodes.after(h.first) != null) ? h.first : null;

  /// OK held on "for you": what to do with it, not opening it.
  Future<void> _judge(MediaItem m) async {
    final said = await showDialog<WatchStatus>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(m.title),
        content: const Text('Полка учится на ответе.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, WatchStatus.dropped), child: const Text('Не моё')),
          TextButton(autofocus: true, onPressed: () => Navigator.pop(c, WatchStatus.planned), child: const Text('Буду смотреть')),
        ],
      ),
    );
    if (said != null) Library.shared.set(m, said);
  }

  void _openCategory(String title, String path) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SectionScreen(title: title, path: path),
    ));
  }

  void _openHistory() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HistoryScreen()));

  /// The same shelves in Kinolet's TV layout.
  Widget _tv() => Scaffold(
        body: error != null && latest.isEmpty
            ? ErrorView(error!, onRetry: () => _load(force: true))
            : ListenableBuilder(
                listenable: Listenable.merge([WatchHistory.shared, Posters.changed]),
                builder: (context, _) {
                  final h = WatchHistory.shared.unfinished;
                  final own = this.own, p = Premium.shared;
                  // Nothing but paid titles on it: no shelf.
                  bool any(List<MediaItem> x) => p.shown(x).isNotEmpty || p.waiting(x);
                  return TvHome(featured: _top, resume: _resume(h), onEvening: () => openEvening(context), shelves: [
                    if (h.isNotEmpty) TvShelf('Продолжить просмотр', watched: h.take(15).toList(), onAll: _openHistory),
                    TvShelf('Киноклуб', doors: _doors),
                    if (any(own.forYou)) TvShelf('Для тебя', items: p.shown(own.forYou), why: own.why, onHold: _judge),
                    if (any(own.short)) TvShelf('Короче 100 минут', items: p.shown(own.short), why: own.why, onHold: _judge),
                    if (any(own.newFilms)) TvShelf('Новое кино', items: Premium.shared.shown(own.newFilms)),
                    if (own.to case final m?) TvShelf('Похоже на «${m.title}»', items: Premium.shared.shown(own.similar)),
                    for (final r in [newest, ...rows])
                      if (any(r.items) || loading)
                        TvShelf(r.title,
                            items: Premium.shared.shown(r.items),
                            onAll: () => _openCategory(r.title, r.path),
                            onEnd: r.open ? () => _readOn(r) : null),
                  ]);
                }),
      );

  @override
  Widget build(BuildContext context) {
    if (Orientation2.tv) return _tv();
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => _load(force: true),
        child: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
          if (_top.isNotEmpty)
            HeroPager(items: _top)
          else if (loading)
            Shimmer(width: double.infinity, height: MediaQuery.paddingOf(context).top + 440, radius: 0)
          else
            SizedBox(height: MediaQuery.paddingOf(context).top + 12),
          if (error != null && latest.isEmpty)
            SizedBox(height: 260, child: ErrorView(error!, onRetry: () => _load(force: true))),
          ListenableBuilder(
            listenable: WatchHistory.shared,
            builder: (context, _) {
              final h = WatchHistory.shared.unfinished;
              if (h.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SectionHeader('Продолжить просмотр', onAll: _openHistory),
                  SizedBox(
                    height: ContinueCard.height,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: h.length.clamp(0, 15),
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (c, i) => ContinueCard(entry: h[i]),
                    ),
                  ),
                ]),
              );
            },
          ),
          const SizedBox(height: 24),
          const SectionHeader('Киноклуб'),
          SizedBox(
            height: DoorFace.height,
            child: ListView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final d in _doors)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: SizedBox(width: DoorFace.width, child: TapCard(onTap: d.open, builder: (_, on) => DoorFace(d, on: on))),
                  ),
              ],
            ),
          ),
          for (final (title, items) in [
            ('Для тебя', own.forYou),
            ('Короче 100 минут', own.short),
            ('Новое кино', own.newFilms),
            if (own.to case final m?) ('Похоже на «${m.title}»', own.similar),
          ])
            if (items.isNotEmpty) ...[
              const SizedBox(height: 24),
              SectionHeader(title),
              PosterRow(items: items, loading: false, onHold: title == 'Для тебя' ? _judge : null),
            ],
          for (final r in [newest, ...rows]) ...[
            const SizedBox(height: 24),
            SectionHeader(r.title, onAll: () => _openCategory(r.title, r.path)),
            _endless(r),
          ],
        ]),
      ),
    );
  }
}

class HeroPager extends StatefulWidget {
  const HeroPager({super.key, required this.items});
  final List<MediaItem> items;

  @override
  State<HeroPager> createState() => _HeroPagerState();
}

class _HeroPagerState extends State<HeroPager> {
  final controller = PageController();
  int index = 0;
  Timer? timer;

  /// The remote is on the "Смотреть" button: the pages stay put (turning took the button away and
  /// the remote lost its place), the arrows turn them.
  bool held = false;

  void turn(int by) {
    if (!controller.hasClients || widget.items.isEmpty) return;
    controller.animateToPage((index + by) % widget.items.length, duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
  }

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (held || !controller.hasClients || widget.items.isEmpty) return;
      controller.animateToPage((index + 1) % widget.items.length,
          duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top, size = MediaQuery.sizeOf(context);
    final wide = wideLayout(context);
    final n = widget.items.length;
    return SizedBox(
      height: wide ? (size.height * .74).clamp(430, 640) : top + 480,
      child: Stack(children: [
        PageView.builder(
          controller: controller,
          itemCount: n,
          onPageChanged: (i) => setState(() => index = i),
          itemBuilder: (c, i) {
            final item = widget.items[i];
            // Only the page on screen takes the focus, not its neighbours at the edges.
            return ExcludeFocus(
              excluding: i != index,
              child: GestureDetector(
                onTap: () => openMedia(context, item),
                child: Stack(fit: StackFit.expand, children: [
                  if (wide)
                    Backdrop(wide: Pictures.known(item.url)?.wide, poster: item.poster, thumb: item.thumb)
                  else ...[
                    Cover(item),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x59000000), Colors.transparent, Color(0xD907080C), K.ink],
                          stops: [0, 0.35, 0.8, 1],
                        ),
                      ),
                    ),
                  ],
                  Positioned(
                    left: K.pad,
                    right: K.pad,
                    bottom: wide ? 26 : 34,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: _words(item, wide)),
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
        if (!wide) Positioned(bottom: 12, left: K.pad, child: Dots(count: n.clamp(0, 12), at: index)),
      ]),
    );
  }

  Widget _words(MediaItem item, bool wide) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('Главное сегодня', style: K.label.copyWith(color: K.amber)),
        const SizedBox(height: 8),
        Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: K.heroFor(item.title, most: wide ? 70 : 46)),
        const SizedBox(height: 10),
        WithImdb(item, (r) => MetaLine(imdb: r, words: [item.year, item.info, item.genre])),
        if (wide && item.summary.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(item.summary, maxLines: 3, overflow: TextOverflow.ellipsis, style: K.body),
        ],
        SizedBox(height: wide ? 20 : 14),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (f) => held = f,
            onKeyEvent: (_, e) {
              if (e is KeyUpEvent) return KeyEventResult.ignored;
              final by = switch (e.logicalKey) {
                LogicalKeyboardKey.arrowLeft => -1,
                LogicalKeyboardKey.arrowRight => 1,
                _ => 0,
              };
              if (by == 0) return KeyEventResult.ignored;
              turn(by + widget.items.length);
              return KeyEventResult.handled;
            },
            child: FilledButton.icon(
              onPressed: () => openMedia(context, item),
              icon: const Icon(CupertinoIcons.play_fill, size: 20),
              label: const Text('Смотреть'),
            ),
          ),
          if (wide) ...[const SizedBox(width: 24), Dots(count: widget.items.length.clamp(0, 12), at: index)],
        ]),
      ]);
}

class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.entry});
  final WatchEntry entry;
  static const width = 240.0, height = width * 9 / 16;

  @override
  Widget build(BuildContext context) {
    void forget() => forgetTitle(context, entry);
    return GestureDetector(
      onSecondaryTap: forget,
      child: TapCard(
        onTap: () => openMedia(context, entry.media),
        onLongPress: forget,
        builder: (context, focused) => SizedBox(
          width: width,
          height: height,
          child: WatchedFace(
            entry,
            on: focused,
            // With a remote it is the menu key or a long OK.
            corner: Orientation2.tv
                ? null
                : Positioned(
                    right: 0,
                    top: 0,
                    child: Semantics(
                      button: true,
                      label: 'Убрать из истории',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: forget,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: CircleAvatar(
                              radius: 12, backgroundColor: Color(0x99000000), child: Icon(CupertinoIcons.xmark, size: 12, color: Colors.white)),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A title left unfinished: its still, the episode and how much is left.
class WatchedFace extends StatelessWidget {
  const WatchedFace(this.entry, {super.key, this.on = false, this.corner});
  final WatchEntry entry;
  final bool on;
  final Widget? corner;

  @override
  Widget build(BuildContext context) {
    final left = formatMinutes((entry.duration - entry.position).clamp(0, double.infinity).toDouble());
    final url = entry.media.url, next = NewEpisodes.after(entry);
    final still = Facts.known(url)?.still(next?.episode ?? entry.episode.id) ?? '';
    // The site's own cover only where IMDb has none.
    final own = Imdb.shared.settled(url);
    return StillCard(
      // The episode's own picture, else the title's wide one or its cover (history saved before
      // 2.9.12 may hold a "data:" placeholder as the episode's picture).
      sample: true,
      art: [still, entry.episode.poster, Imdb.shared.wide(url), Pictures.known(url)?.wide, Imdb.shared.poster(url), if (own) ...[entry.media.poster, entry.media.thumb]]
              .firstWhere(NetImage.usable, orElse: () => '') ??
          '',
      fallback: !own ? '' : NetImage.usable(entry.media.poster) ? entry.media.poster : entry.media.thumb,
      title: entry.media.title,
      note: next != null
          ? '${next.fresh ? 'Вышла новая серия' : 'Дальше'}: ${NewEpisodes.words(next.episode)}'
          : entry.episode.isMovie ? 'осталось $left' : '${entry.episode.shortLabel} · осталось $left',
      part: next == null ? entry.progress : null,
      on: on,
      corner: corner,
    );
  }
}
