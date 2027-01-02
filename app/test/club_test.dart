import 'package:flutter_test/flutter_test.dart';
import 'package:kinolet/core/facts.dart';
import 'package:kinolet/core/library.dart';
import 'package:kinolet/core/models.dart';
import 'package:kinolet/core/new_episodes.dart';
import 'package:kinolet/core/night.dart';
import 'package:kinolet/core/party.dart';
import 'package:kinolet/core/site.dart';
import 'package:kinolet/core/stats.dart';
import 'package:kinolet/core/today.dart';
import 'package:kinolet/core/taste.dart';
import 'package:kinolet/ui/stage.dart';

String _at(int n) => '${SiteClient.base}/$n-film.html';
MediaItem _film(int n, {String genre = 'драма', String year = '2015'}) => MediaItem(url: _at(n), title: 'Фильм $n', year: year, genre: genre);
MediaItem _show(int n) => MediaItem(url: _at(n), title: 'Сериал $n', year: '1-2 сезон');
double _ref(DateTime d) => d.difference(DateTime.utc(2001)).inSeconds.toDouble();

Map _meta(DateTime first, {String status = 'Continuing'}) => {
      'status': status,
      'videos': [
        {'season': 0, 'number': 1, 'released': first.toIso8601String()},
        for (var i = 0; i < 10; i++) {'season': 1, 'number': i + 1, 'released': first.add(Duration(days: 7 * i)).toIso8601String()},
        {'season': 2, 'number': 1},
      ],
      'trailers': [
        {'source': 'abcdefghijk'},
        {'source': '<script>'},
      ],
    };

void main() {
  final now = DateTime(2027, 1, 6, 12); // a Wednesday

  group('facts', () {
    test('every episode has its own still, and what is out is known', () {
      final f = Facts.fromJson(Facts.parse('tt1', _meta(DateTime(2026, 12, 2))).toJson());
      expect(f.still('1-2'), contains('/tt1/1/2/'));
      expect(f.still('1-2'), isNot(f.still('1-3')));
      expect([f.still('0-1'), f.still('2-1'), f.still('0-0')], ['', '', '']); // specials, no date, a film
      expect(f.trailers, ['abcdefghijk']);
      expect(f.out(now), hasLength(6));
      expect([f.next('1-3', now), f.next('1-6', now)], ['1-4', null]);
      expect(['1-10', '1-9', '2-1']..sort(Facts.inOrder), ['1-9', '1-10', '2-1']);
    });

    test('kept for days, and the old ones serve when the base is silent', () async {
      final m = _show(900);
      var asked = 0;
      final was = Facts.look;
      addTearDown(() => Facts.look = was);
      Facts.look = (_) async => ++asked > 1 ? throw Exception('down') : Facts.parse('tt9', _meta(now), read: 0);
      expect((await Facts.find(m))!.id, 'tt9');
      expect((await Facts.find(m))!.id, 'tt9');
      expect(asked, 2);
    });
  });

  test('the week of a followed series, what is unseen, and what to watch next', () {
    final m = _show(901);
    Library.shared.entries[m.url] = LibraryEntry(media: m, status: WatchStatus.watching, kind: MediaKind.series, added: 1, updated: 1);
    addTearDown(() {
      Library.shared.entries.remove(m.url);
      WatchHistory.shared.progress.removeWhere((k, _) => k.startsWith(m.url));
    });
    Facts.keep(m.url, Facts.parse('tt2', _meta(DateTime(2026, 12, 2, 10))));
    EpisodeProgress seen() => EpisodeProgress(position: 100, duration: 100);
    for (final n in [1, 2, 3, 4]) {
      WatchHistory.shared.progress['${m.url}#1-$n'] = seen();
    }
    final all = NewEpisodes.shared, week = all.week(now);
    expect([for (final d in week) d.$1.day], [4, 5, 6, 7, 8, 9, 10]);
    expect([for (final d in week) d.$2.length], [0, 0, 1, 0, 0, 0, 0]);
    expect(week[2].$2.single.episode, '1-6');
    expect([for (final e in all.unseen(now)) e.episode], ['1-6', '1-5']);
    WatchEntry entry(String n) => WatchEntry(
        media: m, episode: EpisodeRef.fromJson({'season': 1, 'number': n, 'title': '', 'sources': []})!, position: 100, duration: 100, updated: 0);
    expect(NewEpisodes.after(entry('4'), now), (episode: '1-5', fresh: true));
    expect(NewEpisodes.after(entry('5'), now), isNull); // not seen to its end
    all.mute(m.url, true);
    expect(all.unseen(now), isEmpty);
    all.mute(m.url, false);
  });

  test('a sheet for each day: only films not seen on the site before', () {
    final f = NewFilms.shared;
    f.take([for (var i = 20; i > 0; i--) _film(i)], now);
    expect(f.days.single.$2, hasLength(6));
    f.take([for (var i = 20; i > 0; i--) _film(i)], now.add(const Duration(days: 1)));
    expect(f.days, hasLength(1));
    f.take([_film(22), _show(23), _film(21), _film(20)], now.add(const Duration(days: 1)));
    expect([for (final m in f.days.first.$2) m.url], [_at(22), _at(21)]);
    f.take([_film(24)], now.add(const Duration(days: 1)));
    expect([for (final m in f.days.first.$2) m.url], [_at(24), _at(22), _at(21)]);
    expect(f.days.last.$2, hasLength(6));
  });

  test('the chart moves from one day to the next, not within a day', () {
    final c = Chart.shared;
    c.take([for (var i = 0; i < 15; i++) _film(i)], now);
    expect(c.top, hasLength(10));
    expect(c.move(_at(0)), isNull);
    c.take([_film(1), _film(0), _film(50), _film(3)], now);
    expect(c.move(_at(1)), isNull);
    c.take([_film(0), _film(60), _film(1), _film(3)], now.add(const Duration(days: 1)));
    expect([c.move(_at(0)), c.move(_at(60)), c.move(_at(1)), c.move(_at(3))], [1, Chart.size + 1, -2, 0]);
    c.take([], now.add(const Duration(days: 2)));
    expect(c.top, hasLength(4));
  });

  test('statistics: only what was watched this year, the day, the film of the year, the tickets', () {
    EpisodeProgress p(DateTime at, {double part = .95, double length = 7200, int? times}) =>
        EpisodeProgress(position: length * part, duration: length, updated: _ref(at), times: times);
    final night = DateTime(2027, 1, 2, 1); // a Saturday, after midnight
    final s = Stats.of(
      {
        '${_at(1)}#0-1': p(night, times: 3),
        '${_at(2)}#0-1': p(DateTime(2027, 1, 3, 20)),
        '${_at(3)}#0-1': p(DateTime(2026, 5, 1, 20)), // last year
        '${_at(4)}#0-1': EpisodeProgress(position: 1, duration: 1, updated: _ref(now)), // marked by hand
        for (var i = 1; i < 7; i++) '${_at(5)}#1-$i': p(DateTime(2027, 1, 4, 10 + i), length: 3600),
      },
      {for (var i = 1; i < 5; i++) _at(i): _film(i, year: i == 2 ? '1975' : '2015'), _at(5): _show(5)},
      {_at(2): 9},
      country: (u) => u == _at(1) ? 'США, Канада' : 'США',
      nights: 1,
      now: now,
    );
    Ticket ticket(String t) => s.tickets.firstWhere((x) => x.title == t);
    expect([s.films, s.series, s.episodes, s.hours], [3, 1, 6, 14]);
    expect(s.best!.url, _at(2)); // the viewer's own mark says more than a count
    expect(s.bestNote, 'твоя оценка 9');
    expect(s.tickets, hasLength(12));
    expect([ticket('Марафон').got, ticket('Ещё раз').got, ticket('Ночной сеанс').have], [true, true, 1]);
    expect([ticket('Вокруг света').have, ticket('Классика').have, ticket('Полный зал').have, ticket('Неделя кино').have], [2, 1, 1, 3]);
    expect(s.tickets.take(s.got).every((t) => t.got), isTrue);
    final none = Stats.of({}, {}, {}, country: (_) => '', nights: 0, now: now);
    expect([none.hours, none.bestDay, none.from, none.best, none.got], [0, -1, null, null, 0]);
  });

  group('movie night', () {
    final party = WatchParty.shared;
    late MovieNight n;
    void come(String id) {
      party.members[id] = PartyMember(id, id, DateTime.now().millisecondsSinceEpoch);
      n.heard('night-in', id, {});
    }

    setUp(() => n = MovieNight(party: party));
    tearDown(() {
      n.end();
      party.members.clear();
    });
    Map<String, dynamic> deal(List<MediaItem> films, {int turn = 0}) => {'deck': [for (final m in films) m.toJson()], 'turn': turn};

    testWidgets('the first film all want is it; one "pass" turns to the next', (t) async {
      n
        ..host = true
        ..again([_film(1), _film(2), _film(3)])
        ..vote(true);
      expect([n.open, n.film!.url], [false, _at(1)]); // alone it is no vote
      come('a');
      come('b');
      n.heard('night-vote', 'a', {'film': _at(1), 'yes': true});
      expect(n.open, isFalse);
      n.heard('night-vote', 'b', {'film': _at(1), 'yes': false});
      expect(n.open, isTrue);
      await t.pump(const Duration(seconds: 2));
      expect(n.film!.url, _at(2));
      n.vote(true);
      n.heard('night-vote', 'a', {'film': _at(2), 'yes': true});
      party.members.remove('b');
      n.heard('left', 'b', {}); // who left is not waited for
      await t.pump(const Duration(seconds: 2));
      expect([n.match!.url, n.all], [_at(2), true]);
    });

    testWidgets('no film all want: the one most want; none wanted: none', (t) async {
      for (final wanted in [true, false]) {
        n
          ..host = true
          ..again([_film(1), _film(2)]);
        come('a');
        for (final i in [1, 2]) {
          n.vote(false);
          n.heard('night-vote', 'a', {'film': _at(i), 'yes': wanted && i == 2});
          await t.pump(const Duration(seconds: 2));
        }
        expect([n.match?.url, n.all, n.nobody], [wanted ? _at(2) : null, false, !wanted]);
      }
    });

    test('a guest sees what the host deals, only titles of known sites, and deals on when the host leaves', () {
      party.members['h'] = PartyMember('h', 'h', 1);
      n.heard('night', 'h', deal([_film(1), MediaItem(url: 'https://elsewhere.example/1.html', title: 'x'), _film(2)], turn: 1));
      expect([n.deck.length, n.film!.url, n.host], [2, _at(2), false]);
      expect(n.voters, {party.me, 'h'});
      party.members.remove('h');
      n.heard('left', 'h', {});
      expect(n.host, isTrue);
    });
  });

  test('why a title is suggested names what was liked', () {
    final t = Taste.read([
      LibraryEntry(media: _film(1, genre: 'драма, детектив'), status: WatchStatus.completed, kind: MediaKind.movie, added: 1, updated: 1, stars: 9),
      LibraryEntry(media: _film(2, genre: 'комедия'), status: WatchStatus.completed, kind: MediaKind.movie, added: 1, updated: 1, stars: 9),
    ], const [], now: 1);
    expect(t.why(_film(3, genre: 'детектив, драма')), 'Похоже на «Фильм 1»: тоже драма, детектив');
    expect(t.why(_film(3, genre: 'вестерн')), '');
  });

  test('Russian counts', () {
    String n(int i) => counted(i, 'фильм', 'фильма', 'фильмов');
    expect([n(1), n(2), n(5), n(11), n(12), n(21), n(22), n(112)], //
        ['фильм', 'фильма', 'фильмов', 'фильмов', 'фильмов', 'фильм', 'фильма', 'фильмов']);
  });
}
