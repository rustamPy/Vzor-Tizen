import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/today.dart';
import 'stage.dart';
import 'theme.dart';
import 'widgets.dart';

/// The films of each day, beside a sheet of a tear-off calendar.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  String? _day;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    setState(() => _error = null);
    try {
      await NewFilms.shared.read(quiet: false);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  static String _name(DateTime d, DateTime now) {
    final ago = DateTime(now.year, now.month, now.day).difference(d).inHours / 24;
    return ago.round() == 0 ? 'Сегодня' : ago.round() == 1 ? 'Вчера' : '${d.day} ${monthsOf[d.month - 1]}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: NewFilms.shared,
        builder: (context, _) {
          final now = DateTime.now(), days = NewFilms.shared.days;
          if (days.isEmpty) {
            return Scaffold(
              appBar: AppBar(title: const Text('Сегодня в Kinolet')),
              body: _error == null ? const Center(child: CircularProgressIndicator()) : ErrorView(_error!, onRetry: _read),
            );
          }
          final at = days.where((d) => dayKey(d.$1) == _day).firstOrNull ?? days.first;
          final films = at.$2;
          Widget chips(double size) => Wrap(spacing: 12, runSpacing: 10, children: [
                for (final (d, l) in days.take(7))
                  ChoiceChip(
                    label: Text('${_name(d, now)}, ${l.length}'),
                    selected: d == at.$1,
                    onSelected: (_) => setState(() => _day = dayKey(d)),
                    labelStyle: K.label.copyWith(
                        fontSize: size, color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? K.amber : K.screen)),
                    padding: EdgeInsets.symmetric(horizontal: size * .5, vertical: size * .35),
                  ),
              ]);
          const about = 'Что появилось на сайте. Вчерашнее не пропадает, его листок рядом.';
          return Stage(
            wide: (context, w) {
              const sheet = 430.0, gap = 20.0;
              final room = w - 56 - sheet - 56 - 56, cols = (room / 210).floor().clamp(3, 6), card = (room - gap * (cols - 1)) / cols;
              return Padding(
                padding: const EdgeInsets.fromLTRB(56, 56, 56, 0),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _Sheet(day: at.$1, films: films.length, width: sheet),
                    const SizedBox(height: 26),
                    SizedBox(width: sheet, child: chips(20)),
                  ]),
                  const SizedBox(width: 56),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Сегодня в Kinolet', style: K.headline.copyWith(fontSize: 80)),
                      const SizedBox(height: 14),
                      Text(about, style: K.body.copyWith(fontSize: 24)),
                      const SizedBox(height: 26),
                      Expanded(
                        child: SingleChildScrollView(
                          key: ValueKey(at.$1),
                          padding: const EdgeInsets.fromLTRB(8, 8, 0, 40),
                          child: Wrap(spacing: gap, runSpacing: gap, children: [
                            for (final (i, m) in films.indexed) StagePoster(m, width: card - 2, first: i == 0 && _day == null),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                ]),
              );
            },
            narrow: (context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Сегодня в Kinolet', style: K.headline.copyWith(fontSize: 38)),
              const SizedBox(height: 14),
              Center(child: _Sheet(day: at.$1, films: films.length, width: 210)),
              const SizedBox(height: 16),
              chips(14),
              const SizedBox(height: 16),
              _grid(films),
            ]),
          );
        },
      );

  Widget _grid(List<MediaItem> films) => LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 24) / 3;
        return Wrap(spacing: 12, runSpacing: 12, children: [for (final m in films) SizedBox(width: w, child: PosterCard(m))]);
      });
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.day, required this.films, required this.width});
  final DateTime day;
  final int films;
  final double width;

  @override
  Widget build(BuildContext context) {
    final k = width / 430;
    Widget hole() => Container(width: 24 * k, height: 24 * k, decoration: const BoxDecoration(color: K.ink, shape: BoxShape.circle));
    return Semantics(
      label: '${day.day} ${monthsOf[day.month - 1]}',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22 * k),
        child: ColoredBox(
          color: K.screen,
          child: SizedBox(
            width: width,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                color: orange,
                height: 86 * k,
                padding: EdgeInsets.symmetric(horizontal: 48 * k),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  hole(),
                  Text(weekdays[day.weekday - 1], style: K.label.copyWith(fontSize: 28 * k, color: K.ink, fontWeight: FontWeight.w800)),
                  hole(),
                ]),
              ),
              SizedBox(
                height: 372 * k,
                child: Center(child: Text('${day.day}', style: K.hero.copyWith(fontSize: 400 * k, height: 1, color: K.ink))),
              ),
              Text(monthsOf[day.month - 1], style: K.headline.copyWith(fontSize: 58 * k, color: K.ink)),
              SizedBox(height: 10 * k),
              Text('$films ${counted(films, 'новый фильм', 'новых фильма', 'новых фильмов')}',
                  style: K.label.copyWith(fontSize: 24 * k, color: K.ink, fontWeight: FontWeight.w800)),
              SizedBox(height: 28 * k),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Ten popular titles on the steps of a chart, their places in huge numbers.
class ChartScreen extends StatefulWidget {
  const ChartScreen({super.key});

  @override
  State<ChartScreen> createState() => _ChartScreenState();
}

class _ChartScreenState extends State<ChartScreen> {
  Object? _error;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    setState(() => _error = null);
    try {
      await Chart.shared.read(quiet: false);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  static const _steps = <double>[330, 290, 254, 222, 194, 170, 150, 134, 120, 108];
  static const _sizes = <double>[190, 150, 138, 126, 116, 108, 100, 92, 86, 74];

  Widget _move(String url, double size) {
    final n = Chart.shared.move(url);
    final (text, color) = switch (n) {
      null => ('', K.muted),
      > Chart.size => ('новый', K.amber),
      0 => ('как вчера', K.muted),
      > 0 => ('$n', K.amber),
      _ => ('${-n}', K.muted),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      // Drawn: the app's letters have no such signs.
      if (n != null && n != 0 && n <= Chart.size) ...[
        Icon(n > 0 ? CupertinoIcons.arrowtriangle_up_fill : CupertinoIcons.arrowtriangle_down_fill,
            size: size * .7, color: color, semanticLabel: n > 0 ? 'выше на' : 'ниже на'),
        SizedBox(width: size * .25),
      ],
      Text(text, style: K.label.copyWith(fontSize: size, color: color, fontWeight: FontWeight.w800)),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Chart.shared,
        builder: (context, _) {
          final top = Chart.shared.top;
          if (top.isEmpty) {
            return Scaffold(
              appBar: AppBar(title: const Text('Сейчас смотрят')),
              body: _error == null ? const Center(child: CircularProgressIndicator()) : ErrorView(_error!, onRetry: _read),
            );
          }
          const about = 'Десять популярных на сайте. Чем выше, тем популярнее.';
          return Stage(
            wide: (context, w) {
              const gap = 14.0;
              final col = (w - 112 - gap * 9) / 10;
              return Stack(children: [
                Positioned(
                  left: 56,
                  top: 52,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Сейчас смотрят', style: K.headline.copyWith(fontSize: 84)),
                    const SizedBox(height: 14),
                    Text(about, style: K.body.copyWith(fontSize: 25)),
                  ]),
                ),
                Positioned(
                  left: 56,
                  right: 56,
                  bottom: 0,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (final (i, m) in top.indexed) ...[
                      if (i > 0) const SizedBox(width: gap),
                      SizedBox(
                        width: col,
                        child: Column(children: [
                          _move(m.url, 20),
                          const SizedBox(height: 10),
                          StagePoster(m, width: col, first: i == 0),
                          const SizedBox(height: 12),
                          Container(
                            height: _steps[i],
                            alignment: Alignment.topCenter,
                            decoration: BoxDecoration(
                                color: i == 0 ? orange : K.slate, borderRadius: const BorderRadius.vertical(top: Radius.circular(12))),
                            child: SizedBox(
                              height: _steps[i].clamp(0, _sizes[i] * 1.1),
                              child: FittedBox(
                                  child: Text('${i + 1}', style: K.hero.copyWith(fontSize: _sizes[i], height: 1.1, color: i == 0 ? K.ink : orange))),
                            ),
                          ),
                        ]),
                      ),
                    ],
                  ]),
                ),
              ]);
            },
            narrow: (context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Сейчас смотрят', style: K.headline.copyWith(fontSize: 42)),
              const SizedBox(height: 8),
              const Text(about, style: K.body),
              const SizedBox(height: 18),
              for (final (i, m) in top.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(children: [
                    SizedBox(
                        width: 84,
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text('${i + 1}', style: K.hero.copyWith(fontSize: i == 0 ? 130 : 96, color: orange)))),
                    SizedBox(width: 92, child: PosterCard(m)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(m.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: K.card.copyWith(fontSize: 21)),
                        const SizedBox(height: 6),
                        _move(m.url, 14),
                      ]),
                    ),
                  ]),
                ),
            ]),
          );
        },
      );
}
