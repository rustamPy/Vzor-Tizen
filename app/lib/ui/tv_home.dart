import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/library.dart';
import '../core/imdb.dart';
import '../core/models.dart';
import '../core/new_episodes.dart';
import 'art.dart';
import 'home.dart' show WatchedFace;
import 'library_screen.dart' show forgetTitle;
import 'stage.dart' show orange;
import 'theme.dart';
import 'widgets.dart';

/// A way from the home screen to one of Kinolet's own pages, as a huge number on a card.
class Door {
  const Door(this.title, this.note, this.big, this.open);
  final String title, note, big;
  final VoidCallback open;
}

class DoorFace extends StatelessWidget {
  const DoorFace(this.door, {super.key, this.on = false});
  final Door door;
  final bool on;
  static const width = 232.0, height = 130.0;

  @override
  Widget build(BuildContext context) => Lit(
        on: on,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ColoredBox(
            color: on ? K.slate : K.night,
            child: Stack(fit: StackFit.expand, children: [
              Positioned(
                right: 10,
                top: -6,
                child: Text(door.big, style: K.hero.copyWith(fontSize: 88, height: 1.05, color: on ? orange : orange.withValues(alpha: .8))),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(door.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: K.card.copyWith(fontSize: 21)),
                  const SizedBox(height: 3),
                  Text(door.note, maxLines: 1, overflow: TextOverflow.ellipsis, style: K.small),
                ]),
              ),
            ]),
          ),
        ),
      );
}

/// A shelf of the TV's home screen.
class TvShelf {
  const TvShelf(this.title, {this.items = const [], this.watched, this.onAll, this.onEnd, this.doors, this.why, this.onHold});
  final String title;
  final List<MediaItem> items;

  /// "Continue watching": wide cards with the place in each, instead of [items].
  final List<WatchEntry>? watched;

  /// Kinolet's own pages instead of [items].
  final List<Door>? doors;

  /// Why a title is on the shelf, above its name.
  final String Function(MediaItem m)? why;

  /// OK held on a title.
  final void Function(MediaItem m)? onHold;

  /// Everything of the shelf: one more card at its end.
  final VoidCallback? onAll;

  /// The remote comes near the last title and the site has more of them.
  final VoidCallback? onEnd;

  int get titles => doors?.length ?? watched?.length ?? items.length;
  int get count => titles == 0 ? 0 : titles + (onAll == null ? 0 : 1);
  MediaItem? item(int i) => i >= titles || doors != null ? null : watched?[i].media ?? items[i];
  bool get wide => watched != null;
  double get card => doors != null ? DoorFace.width : wide ? 300 : 150;
  double get cardHeight => doors != null ? DoorFace.height : wide ? card * 9 / 16 : card * 1.5;
  double get height => _title + cardHeight + _below;
  static const _title = 38.0, _below = 24.0, gap = 18.0;
}

/// Home on a TV, as in Kinolet: the title in hand over the whole screen, and shelves under it. The
/// page holds one focus and keeps its own row and column, so moving along a shelf redraws two cards
/// and the focus can't get lost in a card that was recycled.
class TvHome extends StatefulWidget {
  const TvHome({super.key, required this.featured, required this.shelves, this.onEvening, this.resume});
  final List<MediaItem> featured;
  final List<TvShelf> shelves;

  /// What was left unfinished last: it stands first, and waits there.
  final WatchEntry? resume;

  /// "What to watch": the third button under the featured title.
  final VoidCallback? onEvening;

  @override
  State<TvHome> createState() => _TvHomeState();
}

class _TvHomeState extends State<TvHome> {
  final _node = FocusNode(debugLabel: 'home'), _scroll = ScrollController();
  final _columns = <String, int>{};
  int _hero = 0, _button = 0, _row = -1; // -1: the featured title
  String? _shelfTitle;
  Timer? _turn;
  bool _held = false;

  /// Laid out 675 high (1080p at a Samsung TV's own density), fitted to the screen.
  static const _height = 675.0;

  /// Where the shelves begin: under the featured title, or under the words of the one in hand.
  static const _low = 528.0, _high = 292.0;

  List<TvShelf> get _shelves => widget.shelves;
  bool get _top => _row < 0;
  TvShelf? get _shelf => _top || _row >= _shelves.length ? null : _shelves[_row];
  int get _featured => widget.featured.length + (widget.resume == null ? 0 : 1);

  /// The unfinished title is the one at the top.
  WatchEntry? get _resume => _top && _featured > 0 && _hero % _featured == 0 ? widget.resume : null;
  MediaItem? get _featuredItem {
    if (_featured == 0) return null;
    final i = _hero % _featured - (widget.resume == null ? 0 : 1);
    return i < 0 ? widget.resume!.media : widget.featured[i];
  }

  Door? get _door {
    final s = _shelf;
    return s?.doors == null || s!.titles == 0 ? null : s.doors![_columnOf(s).clamp(0, s.titles - 1)];
  }

  int _columnOf(TvShelf s) => (_columns[s.title] ?? 0).clamp(0, s.count == 0 ? 0 : s.count - 1);
  MediaItem? get _item {
    final s = _shelf;
    // On the "all of it" card the last title stays in sight.
    if (s != null && s.doors == null) return s.titles == 0 ? null : s.item(_columnOf(s).clamp(0, s.titles - 1));
    return _featuredItem;
  }

  @override
  void initState() {
    super.initState();
    _row = _featured == 0 && _shelves.isNotEmpty ? 0 : -1;
    _node.addListener(_focus);
    _turn = Timer.periodic(const Duration(seconds: 9), (_) => _resume == null ? _nextFeatured() : null);
  }

  @override
  void dispose() {
    _turn?.cancel();
    _node.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _focus() => setState(() {});

  /// Shelves come and go above the others ("continue watching"): the remote stays on its own.
  @override
  void didUpdateWidget(TvHome old) {
    super.didUpdateWidget(old);
    if (_top) return;
    final now = _shelves.indexWhere((s) => s.title == _shelfTitle);
    final to = now >= 0 ? now : _row.clamp(-1, _shelves.length - 1);
    if (to == _row) return;
    _row = to;
    _shelfTitle = _shelf?.title;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(_offset(_row));
    });
  }

  double _offset(int row) => row <= 0 ? 0 : _shelves.take(row).fold(0, (a, s) => a + s.height);

  void _toRow(int row) {
    if (row < 0 && _featured == 0) return;
    setState(() {
      _row = row;
      _shelfTitle = _shelf?.title;
    });
    if (!_scroll.hasClients) return;
    MediaQuery.disableAnimationsOf(context)
        ? _scroll.jumpTo(_offset(row))
        : _scroll.animateTo(_offset(row), duration: K.move, curve: K.ease);
  }

  void _nextFeatured([int by = 1]) {
    if (!mounted || !_top || _featured < 2 || !_node.hasFocus) return;
    setState(() => _hero = (_hero + by) % _featured);
  }

  void _pick() {
    final s = _shelf;
    if (s == null) return;
    final c = _columnOf(s), x = s.item(c);
    if (s.doors != null) return c < s.titles ? s.doors![c].open() : null;
    x == null ? s.onAll?.call() : openMedia(context, x);
  }

  void _forget() {
    final s = _shelf, c = s == null ? 0 : _columnOf(s);
    if (s == null || c >= s.titles) return;
    if (s.watched != null) forgetTitle(context, s.watched![c]);
    if (s.item(c) case final x?) s.onHold?.call(x);
  }

  void _press(int button) {
    if (_resume case final w?) {
      final next = NewEpisodes.after(w)?.episode;
      return switch (button) {
        0 => openMedia(context, w.media, play: next ?? ''),
        1 when next == null => openMedia(context, w.media, play: w.episode.id, over: true),
        _ => openMedia(context, w.media),
      };
    }
    if (button == 2) return widget.onEvening?.call();
    final x = _item;
    if (x == null) return;
    // In the list already: its page has the choice what to do with it.
    button == 0 || Library.shared.status(x.url) != null ? openMedia(context, x) : Library.shared.set(x, WatchStatus.planned);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final k = e.logicalKey, again = e is KeyRepeatEvent;
    final ok = k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.gameButtonA;
    const used = KeyEventResult.handled;
    if (ok) {
      // In "continue watching" OK held takes a title out (a Samsung remote has no menu key), so
      // there it opens when let go.
      final holds = _shelf?.watched != null || _shelf?.onHold != null;
      if (e is KeyDownEvent) {
        _held = false;
        if (_top) {
          _press(_button);
        } else if (!holds) {
          _pick();
        } else {
          _held = true;
        }
      } else if (_held) {
        _held = false;
        again ? _forget() : _pick();
      }
      return used;
    }
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (k) {
      case LogicalKeyboardKey.arrowDown:
        if (_row < _shelves.length - 1) _toRow(_row + 1);
      case LogicalKeyboardKey.arrowUp:
        // Held, it stops at the first shelf.
        if (_row > 0 || (_row == 0 && !again)) _toRow(_row - 1);
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight:
        final by = k == LogicalKeyboardKey.arrowLeft ? -1 : 1, s = _shelf;
        if (s == null) {
          if (_button + by case final to when to >= 0 && to < (widget.onEvening == null && _resume == null ? 2 : 3)) {
            setState(() => _button = to);
          } else if (by > 0) {
            if (!again) _nextFeatured();
          } else {
            return again ? used : KeyEventResult.ignored; // to the rail (RootScreen)
          }
          return used;
        }
        final to = _columnOf(s) + by;
        if (to < 0) return again ? used : KeyEventResult.ignored;
        if (to < s.count) setState(() => _columns[s.title] = to);
        if (by > 0 && to >= s.titles - 5) s.onEnd?.call();
      case LogicalKeyboardKey.contextMenu:
        _forget();
      case LogicalKeyboardKey.mediaPlay || LogicalKeyboardKey.mediaPlayPause:
        if (!again && _item != null) openMedia(context, _item!);
      case _:
        return KeyEventResult.ignored;
    }
    return used;
  }

  @override
  Widget build(BuildContext context) => PopScope(
        // Back goes up to the featured title first.
        canPop: _top || _featured == 0,
        onPopInvokedWithResult: (did, _) {
          if (!did) _toRow(-1);
        },
        child: Focus(
          focusNode: _node,
          autofocus: true,
          onKeyEvent: _key,
          child: LayoutBuilder(builder: (context, box) {
            final scale = box.maxHeight / _height;
            if ((scale - 1).abs() < .005) return _page(context, box.maxWidth);
            final q = MediaQuery.of(context), size = Size(box.maxWidth / scale, _height);
            return FittedBox(
              child: SizedBox.fromSize(
                size: size,
                child: MediaQuery(
                  data: q.copyWith(size: size, devicePixelRatio: q.devicePixelRatio * scale),
                  child: Builder(builder: (context) => _page(context, size.width)),
                ),
              ),
            );
          }),
        ),
      );

  Widget _page(BuildContext context, double width) {
    final x = _item;
    return ListenableBuilder(
      listenable: Library.shared,
      builder: (context, _) => ClipRect(
        child: Stack(fit: StackFit.expand, children: [
          ListenableBuilder(listenable: Imdb.shared, builder: (_, _) => Backdrop.of(x, dim: !_top)),
          Positioned(
            left: K.pad,
            top: _top ? 0 : 42,
            width: _top ? 620 : 680,
            height: _top ? _low - 34 : _high - 58,
            child: AnimatedSwitcher(
              duration: K.move,
              // The old words leave at once: two titles over each other can't be read.
              reverseDuration: Duration.zero,
              layoutBuilder: (now, _) => now ?? const SizedBox(),
              child: switch ((_door, x)) {
                (final d?, _) => KeyedSubtree(key: ValueKey(d.title), child: _doorWords(d)),
                (_, null) => const SizedBox(),
                (_, final x?) => KeyedSubtree(key: ValueKey('${x.url}$_top$_hero'), child: _words(x)),
              },
            ),
          ),
          AnimatedPositioned(
            duration: K.move,
            curve: K.ease,
            left: 0,
            right: 0,
            top: _top ? _low : _high,
            height: _height - _high,
            child: ListView.builder(
              controller: _scroll,
              clipBehavior: Clip.none,
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 400),
              itemExtentBuilder: (i, _) => i < _shelves.length ? _shelves[i].height : null,
              itemCount: _shelves.length,
              itemBuilder: (_, i) => AnimatedOpacity(
                // Shelves already passed make way for the words above.
                opacity: i < _row ? 0 : _top || i == _row ? 1 : .55,
                duration: K.move,
                child: _ShelfRow(
                  key: ValueKey(_shelves[i].title),
                  shelf: _shelves[i],
                  width: width,
                  column: _columnOf(_shelves[i]),
                  here: i == _row && _node.hasFocus,
                  onTap: (c) {
                    _node.requestFocus();
                    _columns[_shelves[i].title] = c;
                    _toRow(i);
                    _pick();
                  },
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _doorWords(Door d) => Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(d.title, style: K.headline.copyWith(fontSize: 62)),
        const SizedBox(height: 10),
        Text(d.note, style: K.body),
      ]);

  List<Widget> _resumeButtons(WatchEntry w, bool on) {
    final next = NewEpisodes.after(w), at = Duration(seconds: w.position.round());
    String two(int n) => '$n'.padLeft(2, '0');
    final clock = '${at.inHours > 0 ? '${at.inHours}:${two(at.inMinutes % 60)}' : at.inMinutes}:${two(at.inSeconds % 60)}';
    final film = w.episode.isMovie;
    return [
      GlassButton(next == null ? 'Продолжить с $clock' : 'Смотреть ${next.episode.split('-').last} серию',
          icon: CupertinoIcons.play_fill, on: on && _button == 0, onTap: () => _press(0)),
      const SizedBox(width: 12),
      GlassButton(next != null ? 'О сериале' : film ? 'С начала' : 'Серия с начала', on: on && _button == 1, onTap: () => _press(1)),
      const SizedBox(width: 12),
      GlassButton(film ? 'О фильме' : 'Все серии', on: on && _button == 2, onTap: () => _press(2)),
    ];
  }

  String _place(WatchEntry w) {
    final next = NewEpisodes.after(w);
    if (next != null) return '${next.fresh ? 'Вышла новая серия' : 'Дальше'}: ${NewEpisodes.words(next.episode)}';
    final left = 'осталось ${formatMinutes((w.duration - w.position).clamp(0, double.infinity).toDouble())}';
    return w.episode.isMovie ? left : '${NewEpisodes.words(w.episode.id)}, $left';
  }

  Widget _words(MediaItem x) {
    final listed = Library.shared.status(x.url), on = _node.hasFocus, resume = _resume;
    final why = _top ? '' : _shelf?.why?.call(x) ?? '';
    return Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_top || why.isNotEmpty) ...[
        Text(_top ? (resume == null ? 'Главное сегодня' : 'Остановились здесь') : why,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: K.label.copyWith(color: K.amber)),
        SizedBox(height: _top ? 10 : 6),
      ],
      Text(x.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: K.heroFor(x.title, most: _top ? 74 : 46)),
      SizedBox(height: _top ? 14 : 10),
      WithImdb(x, (r) => MetaLine(imdb: r, words: [x.year, x.info, x.genre])),
      if (resume != null) ...[const SizedBox(height: 12), Text(_place(resume), style: K.label.copyWith(fontSize: 18))],
      if (x.summary.isNotEmpty && resume == null) ...[
        SizedBox(height: _top ? 12 : 8),
        Text(x.summary, maxLines: _top ? 3 : 2, overflow: TextOverflow.ellipsis, style: K.body.copyWith(color: const Color(0xFFE2DED7))),
      ],
      if (_top) ...[
        const SizedBox(height: 22),
        // Three buttons and the dots are wider than the words above.
        SizedBox(
          height: 46,
          child: OverflowBox(
            maxWidth: 900,
            alignment: Alignment.centerLeft,
            child: Row(children: [
          if (resume != null) ..._resumeButtons(resume, on) else ...[
          GlassButton('Смотреть', icon: CupertinoIcons.play_fill, on: on && _button == 0, onTap: () => _press(0)),
          const SizedBox(width: 12),
          GlassButton(listed?.title ?? 'В мой список',
              icon: listed == null ? CupertinoIcons.add : CupertinoIcons.checkmark, on: on && _button == 1, onTap: () => _press(1)),
          if (widget.onEvening != null) ...[
            const SizedBox(width: 12),
            GlassButton('Что посмотреть?', icon: CupertinoIcons.sparkles, on: on && _button == 2, onTap: () => _press(2)),
          ],
          ],
          const SizedBox(width: 24),
          Dots(count: _featured.clamp(0, 12), at: _hero % _featured),
            ]),
          ),
        ),
      ],
    ]);
  }
}

/// A row of cards. The one in hand stays at the left edge and the shelf moves under it, so the eye
/// does not have to follow.
class _ShelfRow extends StatefulWidget {
  const _ShelfRow({super.key, required this.shelf, required this.width, required this.column, required this.here, required this.onTap});
  final TvShelf shelf;
  final double width;
  final int column;
  final bool here;
  final void Function(int i) onTap;

  @override
  State<_ShelfRow> createState() => _ShelfRowState();
}

class _ShelfRowState extends State<_ShelfRow> {
  double get _extent => widget.shelf.card + TvShelf.gap;
  late final _scroll = ScrollController(initialScrollOffset: widget.column * _extent);

  @override
  void didUpdateWidget(_ShelfRow old) {
    super.didUpdateWidget(old);
    if (widget.column == old.column || !_scroll.hasClients) return;
    final to = widget.column * _extent;
    MediaQuery.disableAnimationsOf(context) ? _scroll.jumpTo(to) : _scroll.animateTo(to, duration: K.move, curve: K.ease);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _card(int i) {
    final s = widget.shelf, on = widget.here && i == widget.column;
    if (i >= s.titles) {
      return Lit(
        on: on,
        child: DecoratedBox(
          decoration: BoxDecoration(color: K.night, borderRadius: BorderRadius.circular(10)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(CupertinoIcons.square_grid_2x2, size: 26, color: on ? K.amber : K.muted),
            const SizedBox(height: 10),
            Text('Показать все', style: K.label.copyWith(color: on ? K.screen : K.muted)),
          ]),
        ),
      );
    }
    if (s.doors case final d?) return DoorFace(d[i], on: on);
    final w = s.watched;
    if (w == null) return PosterFace(s.items[i], on: on);
    return WatchedFace(w[i], on: on);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.shelf, empty = s.titles == 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: TvShelf._title,
        child: Padding(
          padding: const EdgeInsets.only(left: K.pad),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AnimatedDefaultTextStyle(duration: K.quick, style: K.shelf.copyWith(color: widget.here ? K.screen : K.muted), child: Text(s.title)),
            if (widget.here && widget.column < s.titles)
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 3),
                child: Text('${widget.column + 1} из ${s.titles}', style: K.small.copyWith(color: K.faint)),
              ),
          ]),
        ),
      ),
      SizedBox(
        height: s.cardHeight,
        child: ListView.builder(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          physics: const ClampingScrollPhysics(),
          // So that the last card can stand at the left edge too.
          padding: EdgeInsets.only(left: K.pad, right: (widget.width - K.pad - _extent).clamp(0, double.infinity)),
          itemExtent: _extent,
          itemCount: empty ? 8 : s.count,
          itemBuilder: (_, i) => Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: s.card,
              height: s.cardHeight,
              child: empty
                  ? DecoratedBox(decoration: BoxDecoration(color: K.night, borderRadius: BorderRadius.circular(10)))
                  : Semantics(
                      button: true,
                      selected: widget.here && i == widget.column,
                      child: GestureDetector(onTap: () => widget.onTap(i), child: RepaintBoundary(child: _card(i))),
                    ),
            ),
          ),
        ),
      ),
    ]);
  }
}
