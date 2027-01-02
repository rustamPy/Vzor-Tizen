import 'dart:math';

import 'detail_cache.dart';
import 'library.dart';
import 'models.dart';
import 'taste.dart';

/// An achievement, as a ticket: [have] of [need].
class Ticket {
  const Ticket(this.title, this.what, this.have, this.need);
  final String title, what;
  final int have, need;
  bool get got => have >= need;
}

/// The viewer's year, read on this device from the history and the list.
class Stats {
  Stats._({required this.hours, required this.films, required this.series, required this.episodes, required this.days,
      required this.from, required this.genres, required this.best, required this.bestNote, required this.tickets});

  final int hours, films, series, episodes;

  /// Hours on each day of the week, from Monday.
  final List<double> days;

  /// The hour of the day most is watched at, null when little is known.
  final int? from;
  final List<String> genres;
  final MediaItem? best;
  final String bestNote;
  final List<Ticket> tickets;

  int get bestDay => days.every((d) => d == 0) ? -1 : days.indexOf(days.reduce(max));
  int get got => tickets.where((t) => t.got).length;

  /// Movie nights with friends that ended in a film.
  static int get nights => (DiskStore.load('nights') as num?)?.toInt() ?? 0;
  static void nightHeld() => DiskStore.save('nights', nights + 1);

  factory Stats.read({DateTime? now}) => Stats.of(
        WatchHistory.shared.progress,
        {
          for (final w in WatchHistory.shared.entries) w.media.url: w.media,
          for (final e in Library.shared.entries.values) e.media.url: e.media,
        },
        {for (final e in Library.shared.entries.values) if ((e.stars ?? 0) > 0) e.media.url: e.stars!},
        country: (url) => DetailCache.get(url)?.country ?? '',
        nights: nights,
        now: now ?? DateTime.now(),
      );

  factory Stats.of(Map<String, EpisodeProgress> progress, Map<String, MediaItem> titles, Map<String, int> stars,
      {required String Function(String url) country, required int nights, required DateTime now}) {
    var seconds = 0.0, late = 0, rewatched = 0, old = 0, allHours = 0.0, allEpisodes = 0, allFilms = 0;
    final days = List.filled(7, 0.0), hours = List.filled(24, 0.0);
    final films = <String>{}, series = <String>{}, seen = <String>{}, genres = <String, int>{}, countries = <String>{};
    final again = <String, int>{}, perDay = <String, int>{}, dates = <DateTime>{};
    var episodes = 0;
    for (final e in progress.entries) {
      final cut = e.key.lastIndexOf('#'), p = e.value;
      if (cut < 0) continue;
      final url = e.key.substring(0, cut), film = e.key.startsWith('0-', cut + 1);
      final at = p.updated == null ? null : refToDate(p.updated!);
      final whole = p.viewings > 0, time = p.duration <= 1 ? 0.0 : p.viewings * p.duration + (p.watched && whole ? 0 : p.position.clamp(0, p.duration));
      allHours += time;
      if (whole) {
        seen.add(url);
        film ? allFilms++ : allEpisodes++;
        if (film) rewatched = max(rewatched, p.viewings);
      }
      if (at == null || at.year != now.year) continue;
      seconds += time;
      if (whole) {
        film ? films.add(url) : series.add(url);
        if (!film) episodes++;
        again[url] = max(again[url] ?? 0, film ? p.viewings : 1);
      }
      // Marked by hand stands at its very end: says when it was marked, not when it was watched.
      if (p.duration <= 1 || p.position >= p.duration) continue;
      days[at.weekday - 1] += min(time, p.duration) / 3600;
      hours[at.hour] += time;
      dates.add(DateTime(at.year, at.month, at.day));
      if (!whole) continue;
      if (at.hour < 5) late++;
      if (!film) perDay['$url|${at.year}-${at.month}-${at.day}'] = (perDay['$url|${at.year}-${at.month}-${at.day}'] ?? 0) + 1;
    }
    for (final url in seen) {
      final m = titles[url];
      for (final c in country(url).split(',')) {
        if (c.trim().isNotEmpty) countries.add(c.trim().toLowerCase());
      }
      if (m == null) continue;
      if (!m.isSeries && (Taste.yearOf(m) ?? 9999) < 1980) old++;
      for (final g in Taste.genresOf(m)) {
        genres[g] = (genres[g] ?? 0) + 1;
      }
    }
    var run = 0;
    for (final d in dates) {
      if (dates.contains(DateTime(d.year, d.month, d.day - 1))) continue;
      var n = 1;
      while (dates.contains(DateTime(d.year, d.month, d.day + n))) {
        n++;
      }
      run = max(run, n);
    }
    int worth(String url) => (stars[url] ?? 0) * 10 + (again[url] ?? 0);
    final known = [for (final u in films) if (titles[u] != null) u]..sort((a, b) => worth(b).compareTo(worth(a)));
    final best = known.firstOrNull;
    final liked = genres.keys.toList()..sort((a, b) => genres[b]!.compareTo(genres[a]!));
    return Stats._(
      hours: (seconds / 3600).round(),
      films: films.length,
      series: series.length,
      episodes: episodes,
      days: days,
      from: hours.every((h) => h == 0) ? null : hours.indexOf(hours.reduce(max)),
      genres: liked.take(2).toList(),
      best: best == null ? null : titles[best],
      bestNote: best == null
          ? ''
          : (stars[best] ?? 0) > 0
              ? 'твоя оценка ${stars[best]}'
              : again[best]! > 1
                  ? 'просмотров: ${again[best]}'
                  : '',
      tickets: [
        Ticket('Первый сеанс', 'Фильм до самых титров', allFilms, 1),
        Ticket('Ночной сеанс', '5 фильмов или серий после полуночи', late, 5),
        Ticket('Марафон', '6 серий одного сериала за день', perDay.values.fold(0, max), 6),
        Ticket('Вокруг света', 'Фильмы из 10 стран', countries.length, 10),
        Ticket('Полный зал', '3 киновечера с друзьями', nights, 3),
        Ticket('Сто часов', '100 часов кино', (allHours / 3600).floor(), 100),
        Ticket('Сериаломан', '100 серий до конца', allEpisodes, 100),
        Ticket('Критик', '20 своих оценок', stars.length, 20),
        Ticket('Всеядный', '12 разных жанров', genres.length, 12),
        Ticket('Ещё раз', 'Один фильм 3 раза', rewatched, 3),
        Ticket('Классика', '5 фильмов старше 1980 года', old, 5),
        Ticket('Неделя кино', '7 дней подряд', run, 7),
      ]..sort((a, b) => a.got == b.got ? (b.have / b.need).compareTo(a.have / a.need) : a.got ? -1 : 1),
    );
  }
}
