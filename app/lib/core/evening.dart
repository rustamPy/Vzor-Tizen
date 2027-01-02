import 'dart:async';
import 'dart:math';

import 'ai_search.dart';
import 'diag.dart';
import 'imdb.dart';
import 'library.dart';
import 'models.dart';
import 'premium.dart';
import 'providers/site_provider.dart';
import 'site.dart';
import 'taste.dart';

/// What is wanted for the evening.
enum EveningKind {
  film('Фильм', '/filmy/', '/films/'),
  series('Сериал', '/serialy/', '/series/'),
  cartoon('Мультфильм', '/multfilmy/', '/cartoons/'),
  anime('Аниме', '/anime/', '/animation/');

  const EveningKind(this.title, this.kinogo, this.rezka);
  final String title, kinogo, rezka;

  /// [m] is of this kind: the genre sections hold all of them together.
  bool has(MediaItem m) {
    final genres = Taste.genresOf(m);
    final anime = genres.any((g) => g.startsWith('аниме')), drawn = genres.any((g) => g.startsWith('мульт'));
    return switch (this) {
      film => !m.isSeries && !anime && !drawn,
      series => m.isSeries && !anime && !drawn,
      cartoon || EveningKind.anime => true, // always read from their own section
    };
  }
}

/// A genre: its name, how the sites begin the word ("драма", "Драмы"), and Kinogo's section.
class EveningGenre {
  const EveningGenre(this.title, this.stem, this.path);
  final String title, stem, path;

  static const all = [
    EveningGenre('Комедия', 'комеди', '/komedia/'),
    EveningGenre('Боевик', 'боевик', '/boevik/'),
    EveningGenre('Триллер', 'триллер', '/trillery/'),
    EveningGenre('Драма', 'драм', '/drama/'),
    EveningGenre('Мелодрама', 'мелодрам', '/melodramy/'),
    EveningGenre('Детектив', 'детектив', '/detektiv/'),
    EveningGenre('Фантастика', 'фантастик', '/fantastika/'),
    EveningGenre('Фэнтези', 'фэнтези', '/fjentezi/'),
    EveningGenre('Приключения', 'приключени', '/prikljuchenija/'),
    EveningGenre('Ужасы', 'ужас', '/uzhasy/'),
    EveningGenre('Криминал', 'криминал', '/kriminal/'),
    EveningGenre('Семейный', 'семейн', '/semejnye/'),
    EveningGenre('Исторический', 'историч', '/istoricheskie/'),
    EveningGenre('Военный', 'военн', '/voennye/'),
    EveningGenre('Биография', 'биограф', '/biografia/'),
    EveningGenre('Документальный', 'документальн', '/dokumentalnye/'),
    EveningGenre('Спорт', 'спорт', '/cportivnye/'),
    EveningGenre('Мюзикл', 'мюзикл', '/mjuzikly/'),
  ];
}

/// From one year to another, both taken in.
class EveningYears {
  const EveningYears(this.title, this.from, this.to);
  final String title;
  final int from, to;

  static const all = [
    EveningYears('2020-е', 2020, 2029),
    EveningYears('2010-е', 2010, 2019),
    EveningYears('2000-е', 2000, 2009),
    EveningYears('До 2000', 1800, 1999),
  ];
}

/// A title to show: its card in the catalogue and, in a few words, why it.
class EveningFilm {
  EveningFilm(this.item, [this.why = '']);
  final MediaItem item;
  String why;

  /// By the beginnings of their words, as in [EveningGenre].
  late final Set<String> genres = stems(item);
  int? get year => Taste.yearOf(item);

  /// IMDb's, or KinoPoisk's from the card while that is not known.
  double get rating => _number(Imdb.shared.of(item.url)) > 0 ? _number(Imdb.shared.of(item.url)) : _number(item.kp);
  static double _number(String s) => double.tryParse(s.replaceAll(',', '.')) ?? 0;

  static Set<String> stems(MediaItem m) =>
      {for (final w in Taste.genresOf(m)) for (final g in EveningGenre.all) if (w.startsWith(g.stem)) g.stem};
}

/// Where the choice takes what it needs (tests give their own).
class EveningSource {
  const EveningSource();

  Future<PageData> section(String path, int n, SiteSort sort) => SiteClient.shared.category(path, n, sort: sort);
  Future<String> ask(String system, String question) => AiSearch.send(system, question);

  /// Learns IMDb's ratings, for [EveningFilm.rating] and the screen.
  Future<void> rate(List<MediaItem> items) => Imdb.shared.hurry(items);

  /// Checks the name in Wikidata, then looks for it in the catalogue.
  Future<MediaItem?> find(AiFilm f) async {
    await AiSearch.find(f);
    return f.item;
  }
}

/// What is being done while the cards are shuffled.
enum EveningStep { taste, catalogue, list }

/// Five titles at a time for the wishes and the viewer's taste. Nothing is kept ready: the neural
/// network names films by what the viewer liked and wishes for now, their names are checked in
/// Wikidata, and the catalogue is searched for them. Only when that gives too few, or the network is
/// busy, are the catalogue's own pages read, and the points choose among them.
class Evening {
  Evening({required this.kind, this.genres = const {}, this.years, this.rating = 0, Random? random, EveningSource? from})
      : _random = random ?? Random(),
        _from = from ?? source;
  final EveningKind kind;
  final Set<EveningGenre> genres;
  final EveningYears? years;

  /// At least; 0: any.
  final double rating;
  final Random _random;
  final EveningSource _from;
  static EveningSource source = const EveningSource();

  void Function(EveningStep)? onStep;

  static const count = 5;

  static const _enoughToChoose = 30, _pages = 3, _patience = Duration(seconds: 20);

  /// For one title or one page of the catalogue: a site that never answers must not keep the cards going.
  static const sitePatience = Duration(seconds: 12);

  /// Named by the network and not looked for yet: the next answer begins with them.
  final _named = <AiFilm>[];
  final _pool = <EveningFilm>[], _ready = <EveningFilm>[];

  /// What was in the pool and what was given, by address; what was shown, by name.
  final _known = <String>{}, _given = <String>{}, _shown = <String>{};

  /// The sections being read, each with its next page.
  late List<(String, int)> _left = [for (final p in paths) (p, 1)];
  late Taste _taste;
  late Set<String> _planned;

  static bool get _kinogo => SiteClient.provider == SiteProvider.kinogo;

  /// The sections of the catalogue looked at.
  List<String> get paths {
    if (!_kinogo) return [kind.rezka];
    final mixed = kind == EveningKind.film || kind == EveningKind.series;
    return [
      // Samsung TVs can't have the site sort: what is popular stands for it, and has older films too.
      if (!SiteClient.canSort && mixed)
        kind == EveningKind.film ? '/collections/35-populjarnye-filmy/' : '/collections/2-populjarnye-serialy/',
      if (mixed && genres.isNotEmpty) ...genres.take(2).map((g) => g.path) else kind.kinogo,
    ];
  }

  static String _bare(String s) => s.toLowerCase().replaceAll('ё', 'е').replaceAll(RegExp(r'[^a-zа-я0-9]+'), ' ').trim();

  /// The wishes and the taste in points.
  double points(EveningFilm f, Taste taste) {
    final hits = genres.where((g) => f.genres.contains(g.stem)).length, y = years, r = f.rating;
    var p = hits == 0 ? 0.0 : 4.0 + 2 * (hits - 1);
    if (y != null && f.year != null) {
      final off = f.year! < y.from ? y.from - f.year! : f.year! - y.to;
      p += off <= 0 ? 3 : off <= 3 ? 1 : 0;
    }
    if (rating > 0) p += r == 0 ? 1 : r >= rating ? 3 : r >= rating - .3 ? 1 : 0;
    p += 3 * taste.likes(f.genres);
    return p + (r > 0 ? (r - 7).clamp(-2, 2) * .5 : 0);
  }

  bool _seen(MediaItem m) => _taste.seen(m) && Library.shared.status(m.url) != WatchStatus.planned && !_planned.contains(_bare(m.title));

  bool _fits(MediaItem m) => kind.has(m) && !_seen(m) && !(Premium.shared.hide && Premium.shared.paid(m.url) == true);

  /// Reads on until there is something to choose among: one section after another, a page of each.
  Future<void> _gather() async {
    for (var round = 0; round < _pages && _left.isNotEmpty && _pool.length < _enoughToChoose; round++) {
      final next = <(String, int)>[];
      Object? failed;
      for (final (path, n) in _left) {
        if (identical(failed, SiteError.timeout)) {
          next.add((path, n)); // the same silence: not waited for once more
          continue;
        }
        try {
          final p = await _from.section(path, n, years == null ? SiteSort.trending : SiteSort.famous)
              .timeout(sitePatience, onTimeout: () => throw SiteError.timeout);
          for (final m in p.cards) {
            if (_known.add(m.url) && _fits(m)) _pool.add(EveningFilm(m));
          }
          if (p.next && p.cards.isNotEmpty) next.add((path, n + 1));
        } catch (e) {
          failed = e;
          next.add((path, n)); // asked again the next time
        }
      }
      _left = next;
      if (failed == null) continue;
      // What came before the line broke is still an answer.
      if (_pool.isEmpty && _ready.isEmpty) throw failed;
      break;
    }
  }

  static const _system = 'You choose films, series, cartoons or anime for one viewer: you get what they liked and what they wish for now. '
      'Name the 10 real, existing titles this viewer will enjoy most, the best first. Judge by mood, themes and directors of what they liked, '
      'not by genre alone; the wishes matter as much as the taste. Well rated ones, known and less known, none they liked or were shown '
      'already, and not several parts of one series of films. Answer ONLY with JSON, every film with all four fields: {"films":[{"orig":'
      '"original title in English or transliterated","ru":"official Russian release title","year":2014,"why":"Отставной киллер мстит за '
      'свою собаку, и остановить его уже некому."}]}. Never leave out "year" and "why". "why" is one whole simple sentence of 7 to 12 words '
      'in correct everyday Russian, Cyrillic letters only: who the hero is and what happens, so that one who never heard of the title '
      'understands what it is about. True facts of this very title, no metaphors, no praise, no spoilers, no names of other films.';

  String _question() => [
        'The viewer wants: ${kind.title.toLowerCase()}'
            '${genres.isEmpty ? '' : '; genres: ${genres.map((g) => g.title.toLowerCase()).join(', ')}'}'
            '${years == null ? '' : '; years: ${years!.title}'}${rating == 0 ? '' : '; rated ${rating.round()} or higher'}.',
        if (AiSearch.favourites(Library.shared.entries.values) case final l when l.isNotEmpty)
          'Liked, best first: ${[for (final e in l) '${e.media.title}${(e.stars ?? 0) > 0 ? ' ${e.stars}/10' : ''}'].join('; ')}.'
        else if (_taste.liked.isNotEmpty)
          'Watched lately: ${_taste.liked.take(12).map((l) => l.media.title).join('; ')}.',
        if (_shown.isNotEmpty) 'Shown already: ${_shown.join('; ')}.',
      ].join('\n');

  /// A whole sentence one can read. The free network slips into other languages in the middle of a
  /// word ("тайм-루п") or gives a scrap ("/Joker"): better the catalogue's own words than such.
  /// Names in Latin letters begin with a capital.
  static bool clean(String why) =>
      why.length <= 130 &&
      why.split(' ').length >= 4 &&
      RegExp('^[«А-ЯЁ0-9]').hasMatch(why) &&
      !RegExp(r'[^\u0000-\u024f\u0400-\u04ff\u2010-\u2026№]|[/\\{}<>_]').hasMatch(why) &&
      !RegExp(r'(?<![A-Za-z])[a-z]{3,}').hasMatch(why);

  Future<void> _ask() async {
    try {
      _named.addAll(AiSearch.parse(await _from.ask(_system, _question()).timeout(_patience)));
      Diag.log('evening', 'ai', {'named': _named.length});
    } catch (e) {
      // Busy, without its key or silent: nobody is kept waiting at the cards for it.
      Diag.log('evening', 'no-ai', {'error': '$e'});
    }
  }

  /// Looks for the named titles, a few at a time: the site is not to be asked everything at once.
  Future<void> _search() async {
    var silent = false;
    while (_named.isNotEmpty && _ready.length < count && !silent) {
      final some = _named.take(4).toList();
      _named.removeRange(0, some.length);
      final cards = await Future.wait(some.map((f) => _from.find(f).timeout(sitePatience, onTimeout: () {
            silent = true;
            return null;
          }).catchError((Object _) => null)));
      for (final (i, m) in cards.indexed) {
        if (m != null && _fits(m) && _given.add(m.url)) _ready.add(EveningFilm(m, some[i].why));
      }
    }
  }

  /// What a title is about: the first sentence of its card, written by people; the network's [EveningFilm.why]
  /// when that is missing or too long for the screen.
  static String about(EveningFilm f) {
    final s = f.item.summary.replaceAll(RegExp(r'\s+'), ' ').trim();
    final first = RegExp(r'^.{20,}?[.!?…](?=\s|$)').firstMatch(s)?[0] ?? s;
    if (first.length > 20 && first.length <= 110) return first;
    if (clean(f.why)) return f.why;
    if (first.isNotEmpty) return first;
    final names = [for (final g in EveningGenre.all) if (f.genres.contains(g.stem)) g.title.toLowerCase()].take(3).join(', ');
    return names.isEmpty ? '' : '${names[0].toUpperCase()}${names.substring(1)}';
  }

  Future<List<EveningFilm>> next() async {
    _taste = Taste.read(Library.shared.entries.values, WatchHistory.shared.entries);
    _planned = {for (final e in Library.shared.entries.values) if (e.status == WatchStatus.planned) _bare(e.media.title)};
    if (_ready.length + _named.length < count) {
      onStep?.call(EveningStep.taste);
      await _ask();
    }
    if (_named.isNotEmpty) onStep?.call(EveningStep.catalogue);
    await _search();
    if (_ready.length < count) {
      onStep?.call(EveningStep.list);
      await _gather();
      final order = {for (final f in _pool) f: points(f, _taste) + _random.nextDouble() * 1.5};
      _pool.sort((a, b) => order[b]!.compareTo(order[a]!));
      while (_ready.length < count && _pool.isNotEmpty) {
        final f = _pool.removeAt(0);
        if (_given.add(f.item.url)) _ready.add(f);
      }
    }
    await _from.rate([for (final f in _ready) f.item]);
    // The network's order, moved by the wishes.
    final order = {for (final (i, f) in _ready.indexed) f: points(f, _taste) - i * .4};
    _ready.sort((a, b) => order[b]!.compareTo(order[a]!));
    final out = _ready.take(count).toList();
    _ready.removeRange(0, out.length);
    for (final f in out) {
      _shown.add(f.item.title);
      f.why = about(f);
    }
    return out;
  }
}
