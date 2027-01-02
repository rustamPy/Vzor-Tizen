import 'detail_cache.dart';
import 'imdb.dart';
import 'library.dart';
import 'models.dart';
import 'site.dart';
import 'taste.dart';

/// The main screen's own shelves ([Taste]) and the titles they choose from: what the screen has
/// loaded, and a few more pages (new films, popular ones, the liked genres) read quietly behind it.
class Suggestions {
  List<MediaItem> forYou = [], newFilms = [], similar = [], short = [];
  Taste? _used;

  /// Why a title is in [forYou].
  String why(MediaItem m) => _used?.why(m) ?? '';

  /// The title [similar] is like.
  MediaItem? to;
  List<MediaItem> _more = [];
  DateTime _read = DateTime(2000);
  String _by = '';

  static const _genres = {
    'боевик': '/boevik/', 'комедия': '/komedia/', 'драма': '/drama/', 'триллер': '/trillery/', 'ужасы': '/uzhasy/', //
    'фантастика': '/fantastika/', 'фэнтези': '/fjentezi/', 'детектив': '/detektiv/', 'криминал': '/kriminal/',
    'мелодрама': '/melodramy/', 'приключения': '/prikljuchenija/', 'семейный': '/semejnye/', 'военный': '/voennye/',
    'исторический': '/istoricheskie/', 'биография': '/biografia/', 'документальный': '/dokumentalnye/', 'вестерн': '/vestern/',
    'спортивный': '/cportivnye/', 'мюзикл': '/mjuzikly/', 'детский': '/detskie/', 'мультфильм': '/multfilmy/', 'аниме': '/anime/',
  };

  static Taste get _taste => Taste.read(Library.shared.entries.values, WatchHistory.shared.entries);

  void restore() {
    final j = DiskStore.load(SiteClient.provider.cacheKey('home_more'));
    if (j is! Map || j['items'] is! List) return;
    _more = [for (final m in (j['items'] as List).whereType<Map>()) MediaItem.fromJson(m.cast<String, dynamic>())];
    _read = DateTime.fromMillisecondsSinceEpoch((j['read'] as num?)?.toInt() ?? 0);
  }

  /// Changes with the list, the marks and what was watched, not with every second of playing.
  static String get _now => [
        for (final e in Library.shared.entries.values) '${e.media.url}${e.status.name}${e.stars ?? ''}',
        for (final w in WatchHistory.shared.entries) '${w.media.url}${w.episode.isMovie && w.progress < .08}',
      ].join();

  /// Chooses again from [loaded] and the rest; false: nothing changed since the last time.
  bool choose(List<MediaItem> loaded, {bool force = false}) {
    final by = _now;
    if (!force && by == _by) return false;
    _by = by;
    final t = _taste;
    // Lists from the top of a page and "similar" ones come without a genre: the fuller copy is kept.
    final pool = <String, MediaItem>{};
    for (final m in [...loaded, ..._more]) {
      if (pool[m.url] == null || pool[m.url]!.genre.isEmpty) pool[m.url] = m;
    }
    final all = pool.values.toList();
    List<MediaItem> near(String url) => DetailCache.get(url)?.related ?? const [];
    List<MediaItem> enough(List<MediaItem> l) => l.length < 5 ? const [] : l;
    forYou = enough(t.forYou(all, similar: near));
    final had = {for (final m in forYou.take(8)) m.url};
    newFilms = enough([for (final m in t.newFilms(all, count: 28)) if (!had.contains(m.url)) m].take(20).toList());
    // Of those whose length is known: IMDb's base has it, the sites don't.
    short = enough([for (final m in t.forYou(all, similar: near, count: 80)) if (!m.isSeries && Imdb.shared.minutes(m.url) > 40 && Imdb.shared.minutes(m.url) < 100) m].take(20).toList());
    _used = t;
    similar = const [];
    to = null;
    for (final l in t.liked.take(5)) {
      final s = near(l.media.url);
      if (s.length < 3) continue;
      final found = enough(t.like(l.media, all, s));
      if (found.isEmpty) continue;
      similar = found;
      to = l.media;
      break;
    }
    return true;
  }

  /// A few more pages to choose from, one after another and every six hours; true when some came.
  Future<bool> read({bool force = false}) async {
    final now = DateTime.now();
    if (!force && _more.isNotEmpty && now.difference(_read).inHours.abs() < 6) return false;
    final paths = SiteClient.provider.suggestions(now.year, _taste.top(3, _genres.keys).map((g) => _genres[g]!));
    final got = <String, MediaItem>{};
    for (final p in paths) {
      try {
        for (final m in (await SiteClient.shared.page('${SiteClient.base}$p', quiet: true)).cards) {
          got[m.url] = m;
        }
      } catch (_) {
        // Not there (a year just begun) or not now: the others will do.
      }
    }
    if (got.length < 20) return false;
    _more = got.values.toList();
    _read = now;
    DiskStore.save(SiteClient.provider.cacheKey('home_more'), {'read': now.millisecondsSinceEpoch, 'items': [for (final m in _more) m.toJson()]});
    return true;
  }
}
