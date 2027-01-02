import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kinolet/core/imdb.dart';
import 'package:kinolet/core/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem film(int n) => MediaItem(url: 'https://site.example/$n-film.html', title: 'Фильм $n', year: '2015');

void main() {
  final imdb = Imdb.shared;
  late List<String> asked;
  setUp(() {
    asked = [];
    imdb
      ..busy = (() => false)
      ..look = (m) async {
        asked.add(m.title);
        return (rating: '7.4', poster: '', id: '', minutes: 0);
      };
  });

  test('the cards on screen are asked for once; those that left are not', () {
    fakeAsync((t) {
      imdb
        ..want(film(1))
        ..want(film(2))
        ..want(film(1)) // the same title in another row
        ..want(film(3))
        ..leave(film(3));
      t.elapse(const Duration(seconds: 5));
      expect(asked, ['Фильм 1', 'Фильм 2']);
      expect([imdb.of(film(1).url), imdb.of(film(3).url)], ['7.4', '']);
      imdb.want(film(1));
      t.elapse(const Duration(seconds: 5));
      expect(asked, hasLength(2));
      expect(t.pendingTimers, isEmpty);
    });
  });

  test('nothing is asked while a film plays, or after the last card left', () {
    fakeAsync((t) {
      imdb
        ..busy = (() => true)
        ..want(film(11));
      t.elapse(const Duration(minutes: 1));
      expect(asked, isEmpty);
      imdb.leave(film(11));
      expect(t.pendingTimers, isEmpty);
    });
  });

  test('the five are asked for at once, and a silent base keeps nobody waiting', () {
    fakeAsync((t) {
      var done = false;
      imdb.hurry([for (var i = 21; i < 26; i++) film(i)]).then((_) => done = true);
      t.flushMicrotasks();
      expect([asked.length, done], [5, true]);
      done = false;
      imdb
        ..look = ((_) => Future.delayed(const Duration(minutes: 1), () => (rating: '8.0', poster: '', id: '', minutes: 0)))
        ..hurry([film(26)]).then((_) => done = true);
      t.elapse(const Duration(seconds: 5));
      expect(done, isTrue);
      t.elapse(const Duration(minutes: 1));
      expect(imdb.of(film(26).url), '8.0'); // later, but not lost
    });
  });

  test('the poster comes with the rating, in the width asked for, and a rating alone does not lose it', () async {
    const link = 'https://m.media-amazon.com/images/M/MV5BNzA@._V1_.jpg';
    final url = film(41).url;
    imdb.look = (_) async => (rating: '8.1', poster: link, id: '', minutes: 0);
    var told = 0;
    void tell() => told++;
    imdb.addListener(tell);
    await imdb.hurry([film(41)]);
    expect(imdb.poster(url), 'https://m.media-amazon.com/images/M/MV5BNzA@._V1_UX500_.jpg');
    expect(imdb.poster(url, width: 320), endsWith('._V1_UX320_.jpg'));
    imdb.note(url, '8.1'); // read on the title's page
    expect([imdb.poster(url).isEmpty, told], [false, 1]);
    imdb.note(url, '8.1', poster: 'https://elsewhere.example/a.jpg');
    expect(imdb.poster(url), '');
    imdb.removeListener(tell);
  });

  test('a known rating does not wait for its poster', () {
    fakeAsync((t) {
      var done = false;
      imdb
        ..note(film(61).url, '7.0')
        ..look = ((_) => Future.delayed(const Duration(seconds: 2), () => (rating: '7.0', poster: '', id: '', minutes: 0)))
        ..hurry([film(61)]).then((_) => done = true);
      t.flushMicrotasks();
      expect(done, isTrue);
      t.elapse(const Duration(seconds: 10));
    });
  });

  test('ratings saved before there were posters stay, and their posters are asked for once', () async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerHour;
    SharedPreferences.setMockInitialValues({
      'imdb.known': jsonEncode({'k51': ['6.6', now], 'k52': ['6.7', now, '', '', 0], 'k53': ['6.8', now, 'MV5B', 'tt1', 95]}),
    });
    await imdb.load();
    expect(imdb.of(film(51).url), '6.6');
    expect(imdb.poster(film(53).url), contains('/MV5B._V1_'));
    expect([imdb.minutes(film(53).url), imdb.wide(film(53).url), imdb.wide(film(52).url)], [95, contains('/tt1/'), '']);
    expect([Imdb.length('116 min'), Imdb.length('1h56min'), Imdb.length('2 h'), Imdb.length('')], [116, 116, 120, 0]);
    await imdb.hurry([film(51), film(52), film(53)]);
    await imdb.hurry([film(51)]);
    expect(asked, ['Фильм 51']);
  });

  test('a failure is not taken for "no rating", and gives the base a rest', () {
    fakeAsync((t) {
      imdb
        ..look = ((m) async {
          asked.add(m.title);
          throw Exception('down');
        })
        ..want(film(31));
      t.elapse(const Duration(seconds: 2));
      imdb.want(film(32));
      t.elapse(const Duration(seconds: 10));
      expect(asked, ['Фильм 31']);
      t.elapse(const Duration(seconds: 30));
      expect(asked, ['Фильм 31', 'Фильм 32']);
    });
  });
}
