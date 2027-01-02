import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kinolet/core/ai_search.dart';
import 'package:kinolet/core/evening.dart';
import 'package:kinolet/core/library.dart';
import 'package:kinolet/core/models.dart';
import 'package:kinolet/core/taste.dart';

MediaItem card(String title, {String year = '2015', String genre = 'фантастика', String kp = '7.5', String summary = 'Герой спасает свой город. Потом отдыхает.'}) =>
    MediaItem(summary: summary, url: 'https://example.test/$title.html', title: title, year: year, genre: genre, kp: kp);

/// A catalogue and a network made up for a test.
class Fake extends EveningSource {
  Fake({this.cards = const [], this.site = const {}, this.named});
  final List<MediaItem> cards;

  /// What a search of the catalogue finds, by the name.
  final Map<String, MediaItem> site;

  /// What the network names, each with its reason; null: it is busy.
  List<(String, String)>? named;
  final asked = <String>[], looked = <String>[], read = <String>[];
  Object? broken;
  bool silent = false;

  @override
  Future<PageData> section(String path, int n, SiteSort sort) async {
    read.add('$path $n');
    if (silent) return Completer<PageData>().future;
    return broken != null ? throw broken! : PageData(cards: n == 1 ? cards : const [], carousel: const [], next: false);
  }

  @override
  Future<String> ask(String system, String question) async {
    asked.add(question);
    if (named == null) throw Exception('busy');
    return jsonEncode({
      'choices': [
        {'message': {'content': jsonEncode({'films': [for (final (ru, why) in named!) {'ru': ru, 'orig': '', 'year': 2015, 'why': why}]})}}
      ]
    });
  }

  @override
  Future<void> rate(List<MediaItem> items) async {}

  @override
  Future<MediaItem?> find(AiFilm f) async {
    looked.add(f.ru);
    if (silent) return Completer<MediaItem?>().future;
    return broken != null ? throw broken! : site[f.ru];
  }
}

EveningGenre genre(String title) => EveningGenre.all.firstWhere((g) => g.title == title);
List<String> names(List<EveningFilm> l) => [for (final f in l) f.item.title];

void main() {
  tearDown(() {
    Library.shared.entries.clear();
    WatchHistory.shared.entries.clear();
  });

  Evening evening(Fake from, {EveningKind kind = EveningKind.film, Set<EveningGenre> genres = const {}, EveningYears? years, double rating = 0}) =>
      Evening(kind: kind, genres: genres, years: years, rating: rating, random: Random(1), from: from);

  test('the wishes give points and shut nothing out', () {
    final e = evening(Fake(), genres: {genre('Фантастика'), genre('Драма')}, years: EveningYears.all[1], rating: 7);
    final taste = Taste.read(const [], const []);
    double p(String g, int year, String kp) =>
        e.points(EveningFilm(card('x', year: '$year', genre: g, kp: kp)), taste);
    final all = p('фантастика, драма', 2015, '7.5');
    expect(all, greaterThan(p('фантастика', 2015, '7.5')));
    expect(p('фантастика', 2015, '7.5'), greaterThan(p('комедия', 2015, '7.5')));
    expect(p('фантастика', 2015, '7.5'), greaterThan(p('фантастика', 2021, '7.5')));
    expect(p('фантастика', 2021, '7.5'), greaterThan(p('фантастика', 1990, '7.5')));
    expect(p('фантастика', 2015, '7.5'), greaterThan(p('фантастика', 2015, '5.0')));
    expect(p('комедия', 1990, '5.0'), isNot(double.negativeInfinity));
  });

  test('the liked genres pull up', () {
    Library.shared.entries['l'] = LibraryEntry(
        media: card('Любимый', genre: 'детектив, драма'), status: WatchStatus.completed, kind: MediaKind.movie, added: nowRef(), updated: nowRef(), stars: 10);
    final taste = Taste.read(Library.shared.entries.values, const []);
    final e = evening(Fake());
    EveningFilm f(String g) => EveningFilm(card(g, genre: g));
    expect(e.points(f('детектив'), taste), greaterThan(e.points(f('комедия'), taste)));
  });

  test('the network names, the catalogue has: no page is read, and the rest waits for the next time', () async {
    final from = Fake(
      site: {for (var i = 0; i < 12; i++) if (i != 1) 'Лента $i': card('Лента $i')},
      named: [for (var i = 0; i < 12; i++) ('Лента $i', 'Герой под номером $i ищет дом.')],
    );
    final steps = <EveningStep>[];
    final e = evening(from)..onStep = steps.add;
    final got = await e.next();
    expect(names(got), hasLength(5));
    expect(names(got), isNot(contains('Лента 1')));
    expect(got.first.item.title, 'Лента 0');
    expect(got.first.why, 'Герой спасает свой город.');
    expect(from.read, isEmpty);
    expect(steps, [EveningStep.taste, EveningStep.catalogue]);
    // The free network would be busy for 45 s: what it named is enough for one more time.
    final more = await e.next();
    expect(more, hasLength(5));
    expect(names(more).toSet().intersection(names(got).toSet()), isEmpty);
    expect(from.asked, hasLength(1));
    from.named = null;
    await e.next();
    expect(from.asked.last, contains('Shown already: Лента 0; '));
  });

  test('too few of the named in the catalogue: its own pages add to them', () async {
    final from = Fake(
      site: {'Лента': card('Лента')},
      named: [('Лента', '/Joker'), ('Выдумка', 'Такой нет')],
      cards: [card('Лента'), for (var i = 0; i < 6; i++) card('Своя $i')],
    );
    final got = await evening(from).next();
    expect(got, hasLength(5));
    expect(names(got).where((n) => n == 'Лента'), hasLength(1));
  });

  test('without the network the points choose, and say why', () async {
    Library.shared.entries['l'] = LibraryEntry(
        media: card('Любимый'), status: WatchStatus.completed, kind: MediaKind.movie, added: nowRef(), updated: nowRef(), stars: 9);
    final from = Fake(cards: [
      for (var i = 0; i < 6; i++) card('Космос $i'),
      for (var i = 0; i < 6; i++) card('Смех $i', genre: 'комедия'),
    ]);
    final got = await evening(from, genres: {genre('Фантастика')}).next();
    expect(names(got).every((n) => n.startsWith('Космос')), isTrue);
    expect(got.first.why, 'Герой спасает свой город.');
  });

  test('a low rating moves a title down', () async {
    final from = Fake(cards: [for (var i = 0; i < 7; i++) card('Лента $i', kp: i < 2 ? '4.0' : '8.0')]);
    expect(names(await evening(from, rating: 7).next()).toSet(), {for (var i = 2; i < 7; i++) 'Лента $i'});
  });

  test('not what was seen, but what was put off; only the kind asked for', () async {
    for (final (name, status) in [('Видел', WatchStatus.completed), ('Отложил', WatchStatus.planned)]) {
      final m = card(name);
      Library.shared.entries[m.url] = LibraryEntry(media: m, status: status, kind: MediaKind.movie, added: nowRef(), updated: nowRef());
    }
    final from = Fake(
      named: [('Видел', 'Уже видел')],
      site: {'Видел': card('Видел')},
      cards: [card('Видел'), card('Отложил'), card('Сезоны', year: '1-2 сезон'), card('Рисованный', genre: 'мультфильм')],
    );
    final e = evening(from);
    expect(names(await e.next()), ['Отложил']);
    expect(await e.next(), isEmpty);
  });

  test('no catalogue: an error, and everything again after it', () async {
    final from = Fake(cards: [card('Лента')], named: [('Иная', '')])..broken = Exception('offline');
    final e = evening(from);
    await expectLater(e.next(), throwsException);
    from.broken = null;
    expect(names(await e.next()), ['Лента']);
  });

  testWidgets('a site that never answers does not keep the cards going', (t) async {
    Object? error;
    final e = evening(Fake(named: [('А', ''), ('Б', '')])..silent = true);
    unawaited(e.next().then((_) {}, onError: (Object x) => error = x));
    await t.pump(Evening.sitePatience);
    await t.pump(Evening.sitePatience);
    expect(error, SiteError.timeout);
  });

  test('what a title is about: its card, then the network, never a scrap', () {
    String about(String summary, String why) => Evening.about(EveningFilm(card('x', summary: summary), why));
    const said = 'Молодой программист проверяет искусственный разум.';
    final long = 'Очень длинное описание, ${'которое всё никак не кончается, ' * 5}и ещё немного.';
    expect(about('Герой спасает свой город. Потом отдыхает.', said), 'Герой спасает свой город.');
    expect(about(long, said), said);
    expect(about('', said), said);
    expect(about(long, '/Joker'), long);
    expect(about('', '/Joker'), 'Фантастика');
  });

  test('words in no language are not shown', () {
    for (final s in ['Динамичный тайм-루п о битве', 'Аллегория в 封闭ном пространстве', 'Загадка extraterrestrial сигнала', '', '/Joker', '/Механический ребенок', 'Реальность']) {
      expect(Evening.clean(s), isFalse, reason: s);
    }
    for (final s in ['Лингвист учится говорить с пришельцами.', 'Мир «Blade Runner» — холодный и красивый…']) {
      expect(Evening.clean(s), isTrue, reason: s);
    }
  });
}
