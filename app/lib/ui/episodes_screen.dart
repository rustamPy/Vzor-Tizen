import 'package:flutter/material.dart';

import '../core/facts.dart';
import '../core/library.dart';
import '../core/new_episodes.dart';
import 'art.dart';
import 'stage.dart';
import 'theme.dart';
import 'widgets.dart';

/// The week of the viewer's series: a column for each day.
class EpisodesScreen extends StatefulWidget {
  const EpisodesScreen({super.key});

  @override
  State<EpisodesScreen> createState() => _EpisodesScreenState();
}

class _EpisodesScreenState extends State<EpisodesScreen> {
  @override
  void initState() {
    super.initState();
    NewEpisodes.shared.read();
  }

  DateTime get _now => DateTime.now();
  bool _today(DateTime d) => d.year == _now.year && d.month == _now.month && d.day == _now.day;

  String _mark(NewEpisode e) => e.watched ? 'Просмотрено' : e.at.isAfter(_now) ? 'Ждём' : 'Вышла';

  Widget _card(NewEpisode e, {double size = 21, bool first = false}) {
    final mark = _mark(e), now = mark == 'Вышла';
    return TapCard(
      first: first,
      onTap: () => openMedia(context, e.media, play: now ? e.episode : null),
      builder: (context, on) => Opacity(
        opacity: now || on ? 1 : .6,
        child: StillCard(
          art: Facts.known(e.media.url)?.still(e.episode) ?? '',
          fallback: NetImage.usable(e.media.poster) ? e.media.poster : e.media.thumb,
          title: e.media.title,
          note: NewEpisodes.words(e.episode),
          on: on,
          corner: Positioned(
            left: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: now ? K.amber : const Color(0xCC07080C), borderRadius: BorderRadius.circular(6)),
              child: Text(mark, style: K.small.copyWith(fontSize: size * .72, color: now ? K.ink : K.screen, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      ),
    );
  }

  String _line(List<NewEpisode> unseen, List<(DateTime, List<NewEpisode>)> week) {
    if (NewEpisodes.shared.followed.isEmpty) return 'Начни смотреть сериал, и его новые серии появятся здесь.';
    final n = unseen.length;
    if (n == 0) return week.every((d) => d.$2.isEmpty) ? 'На этой неделе у твоих сериалов нет новых серий.' : 'Всё, что вышло, уже просмотрено.';
    return 'За две недели вышло: $n ${counted(n, 'серия', 'серии', 'серий')}. На сайте серия может появиться позже.';
  }

  void _choose() => showModalBottomSheet<void>(
        context: context,
        constraints: const BoxConstraints(maxWidth: 620),
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ListenableBuilder(
            listenable: NewEpisodes.shared,
            builder: (_, _) => ListView(shrinkWrap: true, children: [
              Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 6), child: Text('Какие сериалы отслеживать', style: K.headline.copyWith(fontSize: 28))),
              for (final (i, m) in NewEpisodes.candidates.indexed)
                SwitchListTile(
                  autofocus: i == 0,
                  title: Text(m.title),
                  value: !NewEpisodes.shared.muted.contains(m.url),
                  onChanged: (v) => NewEpisodes.shared.mute(m.url, !v),
                ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([NewEpisodes.shared, WatchHistory.shared, Library.shared]),
        builder: (context, _) {
          final week = NewEpisodes.shared.week(), unseen = NewEpisodes.shared.unseen();
          // Of the series that came out last, the first one missed: the player goes on to the others.
          final latest = unseen.where((e) => e.media.url == unseen.first.media.url).lastOrNull;
          Widget buttons(double size) => Wrap(spacing: 14, runSpacing: 10, children: [
                StageButton(latest == null ? 'Назад' : 'Смотреть новую',
                    latest == null ? () => Navigator.of(context).maybePop() : () => openMedia(context, latest.media, play: latest.episode),
                    first: true, size: size),
                if (NewEpisodes.candidates.isNotEmpty) StageButton('Какие сериалы отслеживать', _choose, size: size, quiet: true),
              ]);
          return Stage(
            wide: (context, w) {
              const gap = 18.0;
              final col = (w - 56 * 2 - gap * 6) / 7;
              return Padding(
                padding: const EdgeInsets.fromLTRB(56, 52, 56, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Новые серии', style: K.headline.copyWith(fontSize: 84)),
                  const SizedBox(height: 14),
                  Text(_line(unseen, week), style: K.body.copyWith(fontSize: 25)),
                  const SizedBox(height: 26),
                  buttons(23),
                  const SizedBox(height: 34),
                  Expanded(
                    child: SingleChildScrollView(
                      clipBehavior: Clip.none,
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (final (i, (day, list)) in week.indexed) ...[
                          if (i > 0) const SizedBox(width: gap),
                          SizedBox(
                            width: col,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                                  Text('${day.day}', style: K.hero.copyWith(fontSize: 72, color: _today(day) ? orange : K.screen)),
                                  const SizedBox(width: 10),
                                  Text(_today(day) ? 'сегодня' : weekdaysShort[i],
                                      style: K.label.copyWith(fontSize: 22, color: _today(day) ? orange : K.muted)),
                                ]),
                              ),
                              const SizedBox(height: 8),
                              Container(height: 4, color: _today(day) ? orange : K.slate),
                              const SizedBox(height: 20),
                              if (list.isEmpty) Text('Ничего', style: K.body.copyWith(fontSize: 20, color: K.faint)),
                              for (final e in list) Padding(padding: const EdgeInsets.only(bottom: 20), child: SizedBox(height: 226, width: col, child: _card(e))),
                            ]),
                          ),
                        ],
                      ]),
                    ),
                  ),
                ]),
              );
            },
            narrow: (context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Новые серии', style: K.headline.copyWith(fontSize: 42)),
              const SizedBox(height: 8),
              Text(_line(unseen, week), style: K.body),
              const SizedBox(height: 14),
              buttons(16),
              for (final (i, (day, list)) in week.indexed)
                if (list.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Text(_today(day) ? 'Сегодня' : '${day.day} ${monthsOf[day.month - 1]}, ${weekdays[i]}',
                      style: K.shelf.copyWith(color: _today(day) ? orange : K.screen)),
                  const SizedBox(height: 10),
                  for (final e in list) Padding(padding: const EdgeInsets.only(bottom: 12), child: AspectRatio(aspectRatio: 16 / 9, child: _card(e))),
                ],
            ]),
          );
        },
      );
}
