import 'package:flutter/material.dart';

import '../core/stats.dart';
import 'stage.dart';
import 'theme.dart';

/// The viewer's year: hours in huge numbers, the days of the week, and tickets for what they have done.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  final s = Stats.read();

  String get _counts => [
        '${s.films} ${counted(s.films, 'фильм', 'фильма', 'фильмов')}',
        '${s.series} ${counted(s.series, 'сериал', 'сериала', 'сериалов')}',
        '${s.episodes} ${counted(s.episodes, 'серия', 'серии', 'серий')}',
      ].join(', ');
  static const _on = ['понедельник', 'вторник', 'среду', 'четверг', 'пятницу', 'субботу', 'воскресенье'];
  String get _habit => [
        if (s.bestDay >= 0) 'Чаще всего в ${_on[s.bestDay]}',
        if (s.from != null) 'около ${s.from}:00',
      ].join(', ');
  String get _year => 'за ${DateTime.now().year} год';

  Widget _bars(double height, double size) {
    final most = s.days.fold(0.0, (a, b) => b > a ? b : a);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < 7; i++)
        Expanded(
          child: Semantics(
            label: '${weekdays[i]}: ${s.days[i].toStringAsFixed(1)} ч',
            excludeSemantics: true,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (s.days[i] > 0)
                Text(s.days[i] < 1 ? '<1' : '${s.days[i].round()}',
                    style: K.label.copyWith(fontSize: size, color: i == s.bestDay ? orange : K.muted)),
              const SizedBox(height: 6),
              Container(
                margin: EdgeInsets.symmetric(horizontal: size * .3),
                height: most == 0 ? 4 : 4 + (height - 4) * s.days[i] / most,
                decoration: BoxDecoration(
                    color: i == s.bestDay ? orange : K.slate, borderRadius: const BorderRadius.vertical(top: Radius.circular(6))),
              ),
              const SizedBox(height: 8),
              Text(weekdaysShort[i], style: K.label.copyWith(fontSize: size, color: i == s.bestDay ? K.screen : K.muted)),
            ]),
          ),
        ),
    ]);
  }

  Widget _tickets(double width, int columns, double size) {
    final gap = size * .8, w = (width - gap * (columns - 1)) / columns;
    return Wrap(spacing: gap, runSpacing: gap, children: [for (final t in s.tickets) SizedBox(width: w, child: _TicketFace(t, size))]);
  }

  Widget _ticketsTitle(double size) => Text('Билеты: ${s.got} из ${s.tickets.length}', style: K.headline.copyWith(fontSize: size));

  Widget _hours(double size) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text('${s.hours}', style: K.hero.copyWith(fontSize: size, height: .86, color: orange)),
          SizedBox(width: size * .06),
          Text('${counted(s.hours, 'час', 'часа', 'часов')}\n$_year', style: K.headline.copyWith(fontSize: size * .16)),
        ]),
      );

  @override
  Widget build(BuildContext context) => Stage(
        wide: (context, w) => Padding(
          padding: const EdgeInsets.fromLTRB(56, 48, 56, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              height: 452,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  flex: 6,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Твоё кино', style: K.headline.copyWith(fontSize: 70)),
                    const SizedBox(height: 30),
                    SizedBox(height: 240, child: _hours(270)),
                    const SizedBox(height: 26),
                    Text(_counts, style: K.label.copyWith(fontSize: 25)),
                    if (s.genres.isNotEmpty) Text('Любимое: ${s.genres.join(', ')}', style: K.label.copyWith(fontSize: 22, color: K.muted)),
                  ]),
                ),
                const SizedBox(width: 50),
                Expanded(
                  flex: 5,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Часы по дням недели', style: K.label.copyWith(fontSize: 25)),
                    const SizedBox(height: 4),
                    Text(_habit, style: K.label.copyWith(fontSize: 20, color: K.muted)),
                    const SizedBox(height: 16),
                    SizedBox(height: 340, child: Align(alignment: Alignment.bottomCenter, child: _bars(250, 20))),
                  ]),
                ),
                if (s.best case final m?) ...[
                  const SizedBox(width: 50),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Фильм года', style: K.label.copyWith(fontSize: 25)),
                    const SizedBox(height: 4),
                    Text(s.bestNote, style: K.label.copyWith(fontSize: 20, color: K.muted)),
                    const SizedBox(height: 16),
                    StagePoster(m, width: 230, first: true),
                  ]),
                ],
              ]),
            ),
            const SizedBox(height: 24),
            _ticketsTitle(40),
            const SizedBox(height: 16),
            _tickets(w - 112, 6, 20),
          ]),
        ),
        narrow: (context) => LayoutBuilder(
          builder: (context, box) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Твоё кино', style: K.headline.copyWith(fontSize: 42)),
            const SizedBox(height: 16),
            _hours(170),
            const SizedBox(height: 14),
            Text(_counts, style: K.label),
            if (s.genres.isNotEmpty) Text('Любимое: ${s.genres.join(', ')}', style: K.small),
            const SizedBox(height: 26),
            const Text('Часы по дням недели', style: K.shelf),
            Text(_habit, style: K.small),
            const SizedBox(height: 12),
            _bars(120, 13),
            if (s.best case final m?) ...[
              const SizedBox(height: 26),
              const Text('Фильм года', style: K.shelf),
              if (s.bestNote.isNotEmpty) Text(s.bestNote, style: K.small),
              const SizedBox(height: 12),
              StagePoster(m, width: 150),
            ],
            const SizedBox(height: 26),
            _ticketsTitle(28),
            const SizedBox(height: 12),
            _tickets(box.maxWidth, 2, 15),
          ]),
        ),
      );
}

/// A cinema ticket: torn off at its edges when it is got, pale before.
class _TicketFace extends StatelessWidget {
  const _TicketFace(this.t, this.size);
  final Ticket t;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = t.got ? K.ink : K.screen, soft = t.got ? const Color(0xCC07080C) : K.muted;
    return ClipPath(
      clipper: const _TicketShape(),
      child: Container(
        height: size * 6.5,
        color: t.got ? orange : K.night,
        padding: EdgeInsets.fromLTRB(size * 1.1, size * .7, size * .9, size * .6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: K.card.copyWith(fontSize: size * 1.3, color: ink)),
          SizedBox(height: size * .25),
          Expanded(
            child: Text(t.what,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: K.small.copyWith(fontSize: size * .85, color: soft)),
          ),
          Text(t.got ? 'Получен' : '${t.have} из ${t.need}',
              style: K.label.copyWith(fontSize: size * .9, color: ink, fontWeight: FontWeight.w800)),
        ]),
      ),
    );
  }
}

class _TicketShape extends CustomClipper<Path> {
  const _TicketShape();

  @override
  Path getClip(Size size) {
    final r = size.height * .08;
    var p = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(r)));
    for (final x in [0.0, size.width]) {
      p = Path.combine(PathOperation.difference, p, Path()..addOval(Rect.fromCircle(center: Offset(x, size.height * .5), radius: r)));
    }
    return p;
  }

  @override
  bool shouldReclip(_TicketShape old) => false;
}
