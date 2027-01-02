import 'dart:math';

import 'library.dart';
import 'models.dart';

/// What the viewer likes, read on this device from their list, marks and history, and the titles
/// that suit it. Nothing of it leaves the device.
class Taste {
  Taste._(this._genres, this._seen, this.liked);

  /// How much each genre is liked (about −1 to 1).
  final Map<String, double> _genres;

  /// Everything already watched, begun or put in the list: never suggested.
  final Set<String> _seen;

  /// What was liked, the strongest and latest first.
  final List<({MediaItem media, double weight})> liked;

  bool get known => liked.isNotEmpty;

  static List<String> genresOf(MediaItem m) =>
      [for (final g in m.genre.toLowerCase().split(',')) if (g.trim().isNotEmpty) g.trim()];

  /// The same film under another address is the same film.
  static String _name(MediaItem m) => '${m.title.toLowerCase().replaceAll('ё', 'е').trim()}|${yearOf(m) ?? ''}';

  /// The year of a film; series are listed by their seasons, without one.
  static int? yearOf(MediaItem m) => switch (RegExp(r'\b(19|20)\d\d\b').firstMatch(m.year)) {
        final y? => int.parse(y[0]!),
        null => null,
      };

  /// How a title was taken: its own mark says most, then what was done with it.
  static double _weight(LibraryEntry? e, WatchEntry? w) {
    final stars = e?.stars ?? 0;
    if (stars > 0) return (stars - 5.5) / 2.25;
    // Begun and left at once: says little. A series is judged by the list, not by one episode.
    final left = w != null && w.episode.isMovie && w.progress < .08;
    return switch (e?.status) {
      WatchStatus.completed => 1,
      WatchStatus.planned => .8,
      WatchStatus.dropped => -1.2,
      WatchStatus.watching || null => left ? .1 : .7,
    };
  }

  factory Taste.read(Iterable<LibraryEntry> library, Iterable<WatchEntry> history, {double? now}) {
    final at = now ?? nowRef();
    final list = {for (final e in library) e.media.url: e}, watched = {for (final w in history) w.media.url: w};
    final sums = <String, double>{}, liked = <({MediaItem media, double weight})>[], seen = <String>{};
    var all = 0.0;
    for (final url in {...list.keys, ...watched.keys}) {
      final e = list[url], w = watched[url];
      final m = e != null && e.media.genre.isNotEmpty ? e.media : w?.media ?? e!.media;
      seen
        ..add(url)
        ..add(_name(m));
      // Half of it after three months; an old favourite still counts a little.
      final days = max(0.0, at - max(e?.updated ?? 0, w?.updated ?? 0)) / 86400;
      final weight = _weight(e, w) * max(.25, pow(.5, days / 90));
      final genres = genresOf(m);
      for (final g in genres) {
        sums[g] = (sums[g] ?? 0) + weight / sqrt(genres.length);
      }
      all += weight.abs();
      if (weight >= .3) liked.add((media: m, weight: weight));
    }
    liked.sort((a, b) => b.weight.compareTo(a.weight));
    // One or two titles are no taste yet: they pull gently.
    return Taste._({for (final g in sums.entries) g.key: g.value / (all + 1.5)}, seen, liked);
  }

  bool seen(MediaItem m) => _seen.contains(m.url) || _seen.contains(_name(m));

  /// How much genres are liked, each given by the beginning of its word ("комеди"); about −1 to 1.
  double likes(Iterable<String> stems) {
    if (stems.isEmpty) return 0;
    double one(String stem) => _genres.entries.where((g) => g.key.startsWith(stem)).fold(0.0, (a, g) => a + g.value);
    return stems.fold(0.0, (a, s) => a + one(s)) / sqrt(stems.length);
  }

  /// The best liked genres, among those [among] has.
  List<String> top(int n, Iterable<String> among) {
    final l = [for (final g in among) if ((_genres[g] ?? 0) > .05) g]..sort((a, b) => _genres[b]!.compareTo(_genres[a]!));
    return l.take(n).toList();
  }

  static double _rated(MediaItem m) {
    final kp = double.tryParse(m.kp.replaceAll(',', '.')) ?? 0;
    return kp <= 0 ? 0 : ((kp - 6.3) * .3).clamp(-.9, .7);
  }

  static double _fresh(MediaItem m, int year) => switch (yearOf(m)) {
        null => .1,
        final y => switch (year - y) { <= 0 => .5, 1 => .4, 2 => .2, <= 5 => .05, _ => -.1 },
      };

  /// The best of [pool] by [score], not one genre all along the shelf.
  List<MediaItem> _pick(Iterable<MediaItem> pool, double Function(MediaItem) score, int count) {
    final names = <String>{}, left = <(MediaItem, double)>[];
    for (final m in pool) {
      if (m.title.isNotEmpty && !seen(m) && names.add(m.url) && names.add(_name(m))) left.add((m, score(m)));
    }
    left.sort((a, b) => b.$2.compareTo(a.$2));
    final out = <MediaItem>[], had = <String, int>{};
    while (out.length < count && left.isNotEmpty) {
      double value((MediaItem, double) x) => x.$2 - .12 * (had[genresOf(x.$1).firstOrNull ?? ''] ?? 0);
      final best = left.reduce((a, b) => value(b) > value(a) ? b : a);
      left.remove(best);
      out.add(best.$1);
      final g = genresOf(best.$1).firstOrNull ?? '';
      had[g] = (had[g] ?? 0) + 1;
    }
    return out;
  }

  double _suits(MediaItem m, Map<String, double> rare) {
    final genres = genresOf(m);
    if (genres.isEmpty) return 0;
    return genres.fold(0.0, (a, g) => a + (_genres[g] ?? 0) * (rare[g] ?? 1)) / sqrt(genres.length);
  }

  /// A genre half of the [pool] has (drama) tells less than a rare one.
  static Map<String, double> _rare(List<MediaItem> pool) {
    final n = <String, int>{};
    for (final m in pool) {
      for (final g in genresOf(m).toSet()) {
        n[g] = (n[g] ?? 0) + 1;
      }
    }
    return {for (final e in n.entries) e.key: (log((pool.length + 1) / e.value) / 2).clamp(.4, 1.6)};
  }

  /// "For you". [similar]: what the site calls similar to a title, a hint only.
  List<MediaItem> forYou(List<MediaItem> pool, {List<MediaItem> Function(String url)? similar, int? year, int count = 20}) {
    if (!known) return const [];
    final now = year ?? DateTime.now().year, rare = _rare(pool), hint = <String, double>{};
    for (final l in liked.take(12)) {
      for (final m in similar?.call(l.media.url) ?? const <MediaItem>[]) {
        hint[m.url] = min(.6, (hint[m.url] ?? 0) + .3 * l.weight);
      }
    }
    return _pick(pool.where((m) => m.genre.isNotEmpty && _suits(m, rare) > 0),
        (m) => 3 * _suits(m, rare) + _rated(m) + _fresh(m, now) + (hint[m.url] ?? 0), count);
  }

  /// Why [m] is among them, in plain words: what the viewer liked that is nearest to it. Empty: nothing is.
  String why(MediaItem m) {
    final mine = genresOf(m).toSet(), near = <({MediaItem media, Set<String> same})>[];
    for (final l in liked.take(40)) {
      final same = genresOf(l.media).toSet().intersection(mine);
      if (same.isNotEmpty && l.media.url != m.url) near.add((media: l.media, same: same));
    }
    if (near.isEmpty) return '';
    final most = near.map((n) => n.same.length).reduce(max);
    final best = near.where((n) => n.same.length == most).take(2).toList();
    final same = best.map((n) => n.same).reduce((a, b) => a.intersection(b).isEmpty ? a : a.intersection(b)).take(2);
    return 'Похоже на ${best.map((n) => '«${n.media.title}»').join(' и ')}: тоже ${same.join(', ')}';
  }

  /// Films of this year and the last, the better and the more suiting first. With no history: by rating.
  List<MediaItem> newFilms(List<MediaItem> pool, {int? year, int count = 20}) {
    final now = year ?? DateTime.now().year, rare = _rare(pool);
    bool film(MediaItem m, int ago) => !m.isSeries && (yearOf(m) ?? 0) >= now - ago;
    final from = pool.where((m) => film(m, 1)).length >= 8 ? 1 : 2;
    return _pick(pool.where((m) => film(m, from)), (m) => 2 * _suits(m, rare) + 1.3 * _rated(m) + _fresh(m, now), count);
  }

  /// Titles near to one just liked: the site's own [similar] that share a genre with it, then others.
  List<MediaItem> like(MediaItem m, List<MediaItem> pool, List<MediaItem> similar, {int count = 20}) {
    final genres = genresOf(m).toSet(), rare = _rare(pool), known = {for (final p in pool) p.url: p};
    final near = {for (final s in similar) s.url};
    double close(MediaItem x) {
      final g = genresOf(x);
      if (g.isEmpty || genres.isEmpty) return 0;
      return g.where(genres.contains).fold(0.0, (a, v) => a + (rare[v] ?? 1)) / sqrt(g.length * genres.length);
    }

    // A similar title of unknown genre is believed; one known to share none is not.
    final all = [for (final s in similar) known[s.url] ?? s, ...pool.where((p) => !near.contains(p.url) && close(p) >= .6)];
    return _pick(all.where((x) => x.url != m.url && (x.genre.isEmpty || close(x) > 0)),
        (x) => (near.contains(x.url) ? 1 : 0) + close(x) + .5 * _rated(x), count);
  }
}
