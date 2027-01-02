import 'package:flutter/material.dart';

import '../core/evening.dart';
import '../core/library.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../core/taste.dart';
import '../core/tizen.dart';
import 'art.dart';
import 'shuffle.dart';
import 'theme.dart';
import 'widgets.dart';

void openEvening(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EveningScreen()));

enum _At { wishes, shuffle, top }

/// "Что посмотреть": a few wishes, two hands that shuffle the cards while the films are chosen, and
/// five of them with their places in huge numbers. Wide screens are laid out on a stage of 1600×900
/// that is scaled as a whole; on a phone the same goes down the page.
class EveningScreen extends StatefulWidget {
  const EveningScreen({super.key});

  @override
  State<EveningScreen> createState() => _EveningScreenState();
}

class _EveningScreenState extends State<EveningScreen> {
  // Kept while the app runs: the next evening begins with the same wishes.
  static EveningKind kind = EveningKind.film;
  static final genres = <EveningGenre>{};
  static EveningYears? years;
  static double rating = 0;

  final _go = FocusNode(debugLabel: 'shuffle'), _play = FocusNode(debugLabel: 'play');
  late List<MediaItem> _liked;
  Evening? _evening;
  _At _at = _At.wishes;
  List<EveningFilm> _five = const [];
  List<MediaItem>? _dealt;
  String _said = '', _note = '';
  int _turn = 0, _place = 0;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    _readLiked();
  }

  void _readLiked() {
    final taste = Taste.read(Library.shared.entries.values, WatchHistory.shared.entries);
    _liked = [for (final l in taste.liked.take(8)) l.media];
  }

  @override
  void dispose() {
    _go.dispose();
    _play.dispose();
    super.dispose();
  }

  /// Once it is on screen.
  void _focus(FocusNode n) => WidgetsBinding.instance
    ..addPostFrameCallback((_) => mounted && n.context != null ? n.requestFocus() : null)
    ..ensureVisualUpdate();

  void _wish(VoidCallback change) => setState(() {
        change();
        _evening = null;
        _note = '';
      });

  void _back([String note = '']) {
    setState(() {
      _turn++;
      _at = _At.wishes;
      _note = note;
      _dealt = null;
      _place = _again = 0;
      _shown = false;
      _readLiked();
    });
    _focus(_go);
  }

  Future<void> _shuffle() async {
    final e = _evening ??= Evening(kind: kind, genres: {...genres}, years: years, rating: rating);
    final turn = ++_turn;
    setState(() {
      _at = _At.shuffle;
      _dealt = null;
      _place = 0;
      _shown = false;
      _said = _words(EveningStep.taste);
    });
    e.onStep = (s) {
      if (mounted && turn == _turn) setState(() => _said = _words(s));
    };
    List<EveningFilm> got;
    try {
      got = await e.next();
    } catch (x) {
      if (mounted && turn == _turn) _back('$x');
      return;
    }
    if (!mounted || turn != _turn) return;
    if (got.isEmpty) return _back('Больше ничего не нашлось. Измени жанр, годы или рейтинг.');
    setState(() {
      _five = got;
      _dealt = [for (final f in got) f.item];
    });
  }

  String _words(EveningStep s) => switch (s) {
        EveningStep.taste => 'Подбираю по твоему вкусу',
        EveningStep.catalogue => 'Ищу их в каталоге',
        EveningStep.list => 'Смотрю, что ещё есть',
      };

  /// What the liked titles are sent to, in so many words.
  String get _privacy => _liked.isEmpty
      ? 'Отметь в «Моё», что тебе понравилось, и выбор станет точнее.'
      : 'Учту, что тебе понравилось. Эти названия и оценки уйдут нейросети ${switch (Settings.shared.aiProvider) {
          'groq' => 'Groq',
          'gemini' => 'Google Gemini',
          'openai' => 'OpenAI',
          _ => 'Pollinations',
        }}.';

  bool get _still => Tizen.light || MediaQuery.disableAnimationsOf(context);

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _at == _At.wishes,
        onPopInvokedWithResult: (did, _) {
          if (!did) _back();
        },
        child: Scaffold(
          body: LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= 720 && box.maxWidth > box.maxHeight;
            return Stack(children: [
              Positioned.fill(child: wide ? _stage() : SafeArea(child: _column(box.biggest))),
              // The arm comes out of the dark beside the menu, not cut off by it.
              if (wide && Orientation2.tv && _at == _At.shuffle)
                const Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 72,
                  child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [K.ink, Color(0x0007080C)])))),
                ),
              if (!Orientation2.tv)
                const Positioned(left: 0, top: 0, child: SafeArea(child: Padding(padding: EdgeInsets.all(8), child: BackButton()))),
            ]);
          }),
        ),
      );

  // ---- a wide screen

  Widget _stage() => ClipRect(
        child: Center(
          child: FittedBox(
            child: SizedBox(
              width: 1600,
              height: 900,
              child: Stack(clipBehavior: Clip.none, children: [
                if (_at == _At.shuffle) ...[
                  if (_place > 0) Positioned.fill(child: _Count(_place, still: _still)),
                  if (_dealt == null || _place == 0)
                    Positioned(left: 40, right: 40, top: 50, child: Text(_said, textAlign: TextAlign.center, maxLines: 1, style: K.headline.copyWith(fontSize: 72))),
                ],
                if (_shown) ..._top(),
                // The same deck all along, whatever comes before it.
                Positioned.fill(key: const ValueKey('deck'), child: _deck(deals: true)),
                if (_at == _At.wishes) ..._wishes(),
              ]),
            ),
          ),
        ),
      );

  Widget _deck({required bool deals}) => Deck(
        mode: switch (_at) { _At.wishes => deals ? DeckMode.fan : DeckMode.away, _At.shuffle || _At.top => DeckMode.shuffle },
        // "Ещё" starts the same deck anew.
        key: ValueKey(_at == _At.wishes ? 0 : _again),
        liked: _liked,
        five: _dealt,
        still: _still,
        deals: deals,
        onCount: (n) => setState(() => _place = n),
        onShown: () => setState(() {
          _shown = true;
          _at = _At.top;
        }),
        onDone: () => _focus(_play),
      );
  int _again = 0;

  List<Widget> _wishes() => [
        Positioned(left: 96, top: 58, child: Text('Что посмотреть', style: K.headline.copyWith(fontSize: 80))),
        Positioned(left: 96, top: 166, width: 850, child: _rows(20)),
        Positioned(left: 96, top: 786, child: _button('Перемешать', _shuffle, node: _go, first: true)),
        if (_note.isNotEmpty)
          Positioned(left: 380, top: 790, width: 600, child: Text(_note, maxLines: 2, style: K.body.copyWith(fontSize: 22, color: K.muted))),
        Positioned(
            right: 64, top: 64, width: 480, child: Text(_privacy, textAlign: TextAlign.right, style: K.body.copyWith(fontSize: 21, height: 1.3, color: K.muted))),
      ];

  List<Widget> _top() {
    final best = _five.first;
    return [
      Positioned(left: 52, top: -24, child: _Pop(still: _still, child: _number(1, 660))),
      for (final (i, f) in _five.indexed.skip(1))
        Positioned(
          left: Deck.place(i + 1).$1.dx - 202,
          top: 597,
          width: 350,
          height: 300,
          child: _Pop(still: _still, after: i * 120, child: _next(i + 1, f)),
        ),
      Positioned(
        left: 730,
        top: 62,
        width: 800,
        child: _Pop(
          still: _still,
          after: 300,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Смотри сегодня', style: K.body.copyWith(fontSize: 24, color: K.muted)),
            const SizedBox(height: 10),
            Text(best.item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: K.heroFor(best.item.title, most: 100)),
            const SizedBox(height: 16),
            WithImdb(best.item, (r) => Text(_facts(best, r), maxLines: 2, overflow: TextOverflow.ellipsis, style: K.label.copyWith(fontSize: 25))),
            const SizedBox(height: 14),
            Text(best.why, maxLines: 3, overflow: TextOverflow.ellipsis, style: K.body.copyWith(fontSize: 26, height: 1.35)),
            const SizedBox(height: 26),
            Row(children: [
              _button('Смотреть', () => openMedia(context, best.item), node: _play),
              const SizedBox(width: 16),
              _button('Перемешать ещё', _more),
            ]),
          ]),
        ),
      ),
    ];
  }

  void _more() {
    _again++;
    _shuffle();
  }

  String _facts(EveningFilm f, String imdb) => [
        if (imdb.isNotEmpty) 'IMDb $imdb',
        f.item.year.isNotEmpty ? f.item.year : '${f.year ?? ''}',
        for (final g in EveningGenre.all) if (f.genres.contains(g.stem)) g.title.toLowerCase(),
      ].where((s) => s.isNotEmpty).take(5).join('  ·  ');

  Widget _number(int n, double size) =>
      Text('$n', style: K.hero.copyWith(fontSize: size, height: 1, color: Deck.orange), textScaler: TextScaler.noScaling);

  /// Places 2 to 5: the card itself lies above, from the deck.
  Widget _next(int n, EveningFilm f) => Semantics(
        label: '$n. ${f.item.title}',
        button: true,
        child: TapCard(
          onTap: () => openMedia(context, f.item),
          builder: (context, on) => DecoratedBox(
            decoration: BoxDecoration(
              color: on ? K.glass : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: on ? K.amber : Colors.transparent, width: 4),
            ),
            child: Stack(children: [
              Positioned(left: 4, top: 2, child: _number(n, 230)),
              Positioned(
                left: 278,
                top: 20,
                width: 66,
                child: WithImdb(
                  f.item,
                  (r) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (r.isNotEmpty) ...[
                      Text(r, style: K.label.copyWith(fontSize: 29)),
                      Text('IMDb', style: K.small.copyWith(fontSize: 18)),
                    ],
                    if (f.year != null) Text('${f.year}', style: K.small.copyWith(fontSize: 18)),
                  ]),
                ),
              ),
              Positioned(
                // Under the poster, which begins here.
                left: 129,
                right: 4,
                top: 232,
                child: Text(f.why, maxLines: 3, overflow: TextOverflow.ellipsis, style: K.small.copyWith(fontSize: 16, height: 1.18)),
              ),
            ]),
          ),
        ),
      );

  Widget _button(String text, VoidCallback onPressed, {FocusNode? node, bool first = false, double size = 25}) => FilledButton(
        focusNode: node,
        autofocus: first, // one press of OK is enough for an answer
        onPressed: onPressed,
        style: FilledButton.styleFrom(
            padding: EdgeInsets.symmetric(horizontal: size * 1.35, vertical: size * .75), textStyle: K.label.copyWith(fontSize: size, fontWeight: FontWeight.w800)),
        child: Text(text),
      );

  // ---- the wishes, on any screen

  Widget _rows(double size) {
    Widget chip(String name, bool on, VoidCallback pick) => ChoiceChip(
          label: Text(name),
          selected: on,
          onSelected: (_) => _wish(pick),
          labelStyle: K.label.copyWith(fontSize: size, color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? K.amber : K.screen)),
          padding: EdgeInsets.symmetric(horizontal: size * .4, vertical: size * .3),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
    Widget row(String title, List<Widget> chips) => Padding(
          padding: EdgeInsets.only(bottom: size * .8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: K.small.copyWith(fontSize: size * .9)),
            SizedBox(height: size * .35),
            Wrap(spacing: size * .45, runSpacing: size * .45, children: chips),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      row('Что', [for (final k in EveningKind.values) chip(k.title, k == kind, () => kind = k)]),
      row('Жанр, можно несколько', [
        chip('Любой', genres.isEmpty, genres.clear),
        for (final g in EveningGenre.all) chip(g.title, genres.contains(g), () => genres.remove(g) || genres.add(g)),
      ]),
      row('Годы', [
        chip('Любые', years == null, () => years = null),
        for (final y in EveningYears.all) chip(y.title, y == years, () => years = y),
      ]),
      row('IMDb', [
        for (final (name, r) in const [('Любой', 0.0), ('От 6', 6.0), ('От 7', 7.0), ('От 8', 8.0)]) chip(name, r == rating, () => rating = r),
      ]),
    ]);
  }

  // ---- a phone

  Widget _column(Size size) {
    if (_at == _At.shuffle) {
      return Column(children: [
        const SizedBox(height: 72),
        SizedBox(
            height: 110,
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(_said, textAlign: TextAlign.center, style: K.headline.copyWith(fontSize: 34)))),
        Expanded(
          child: ClipRect(
            child: OverflowBox(
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              child: SizedBox(
                // The hands and the cards fill the width, the arms go out of sight.
                width: size.width * 1.6,
                height: size.width * .9,
                child: FittedBox(child: SizedBox(width: 1600, height: 900, child: _deck(deals: false))),
              ),
            ),
          ),
        ),
      ]);
    }
    return SingleChildScrollView(
      key: ValueKey(_at),
      padding: const EdgeInsets.fromLTRB(16, 56, 16, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_at == _At.wishes) ...[
          Text('Что посмотреть', style: K.headline.copyWith(fontSize: 40)),
          const SizedBox(height: 16),
          _rows(15),
          if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_note, style: K.small)),
          _button('Перемешать', _shuffle, node: _go, size: 18),
          const SizedBox(height: 14),
          Text(_privacy, style: K.small),
        ] else ...[
          for (final (i, f) in _five.indexed) _Pop(still: _still, after: i * 120, child: _line(i + 1, f)),
          const SizedBox(height: 8),
          _button('Перемешать ещё', _more, node: _play, size: 18),
        ],
      ]),
    );
  }

  Widget _line(int n, EveningFilm f) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: n == 1 ? 76 : 48, child: FittedBox(alignment: Alignment.topLeft, fit: BoxFit.scaleDown, child: _number(n, n == 1 ? 170 : 96))),
          SizedBox(width: n == 1 ? 130 : 92, child: PosterCard(f.item)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.item.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: K.card.copyWith(fontSize: n == 1 ? 26 : 20)),
              const SizedBox(height: 6),
              WithImdb(f.item, (r) => MetaLine(imdb: r, words: [if (f.year != null) '${f.year}'])),
              const SizedBox(height: 6),
              Text(f.why, maxLines: 5, overflow: TextOverflow.ellipsis, style: K.small),
            ]),
          ),
        ]),
      );
}

/// The place being dealt, as tall as the screen: it lands, stays a moment and is gone.
class _Count extends StatelessWidget {
  const _Count(this.n, {required this.still});
  final int n;
  final bool still;

  @override
  Widget build(BuildContext context) => still
      ? const SizedBox()
      : TweenAnimationBuilder(
          key: ValueKey(n),
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 430),
          builder: (_, t, child) => Opacity(
            opacity: t < .3 ? t / .3 : t < .65 ? 1 : (1 - t) / .35,
            child: Transform.scale(scale: t < .3 ? 1.7 - .7 * Curves.easeOut.transform(t / .3) : t < .65 ? 1 : 1 - .08 * (t - .65) / .35, child: child),
          ),
          child: OverflowBox(
            minWidth: 0,
            minHeight: 0,
            maxHeight: double.infinity,
            alignment: const Alignment(0, -.4),
            child: Text('$n', textScaler: TextScaler.noScaling, style: K.hero.copyWith(fontSize: 860, height: 1, color: Deck.orange)),
          ),
        );
}

/// Comes in with a little bounce, [after] so many ms.
class _Pop extends StatelessWidget {
  const _Pop({required this.child, required this.still, this.after = 0});
  final Widget child;
  final bool still;
  final int after;

  @override
  Widget build(BuildContext context) => still
      ? child
      : TweenAnimationBuilder(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: Duration(milliseconds: 420 + after),
          builder: (_, t, child) {
            final k = ((t * (420 + after) - after) / 420).clamp(0.0, 1.0);
            return Opacity(opacity: k, child: Transform.scale(scale: 1.4 - .4 * Curves.easeOutBack.transform(k), child: child));
          },
          child: child,
        );
}
