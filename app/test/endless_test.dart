import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kinolet/core/imdb.dart';
import 'package:kinolet/core/models.dart';
import 'package:kinolet/ui/tv_home.dart';
import 'package:kinolet/ui/widgets.dart';

List<MediaItem> _ten(int page) => [
      for (var i = 0; i < 10; i++) MediaItem(url: 'https://kinogo-films.vip/$page-$i.html', title: 'Фильм $page-$i', poster: '', thumb: ''),
    ];

/// The site gives ten titles a page, which a wide screen holds without anything to scroll.
void main() {
  // No ratings are asked for.
  setUp(() => Imdb.shared.look = (_) async => (rating: '', poster: '', id: '', minutes: 0));
  void tv(WidgetTester t) {
    t.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Orientation2.tv = true;
    addTearDown(() => Orientation2.tv = false);
  }

  testWidgets('a section reads on by itself and with the remote, past a hundred titles', (t) async {
    tv(t);
    final asked = <int>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PagedGrid(load: (n) async {
          asked.add(n);
          return PageData(cards: _ten(n), carousel: const [], next: n < 15);
        }),
      ),
    ));
    await t.pumpAndSettle();
    expect(asked.length, greaterThan(2), reason: 'more than the screen holds, before any key');
    expect(asked.length, lessThan(10), reason: 'not the whole site at once');
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    for (var i = 0; i < 30; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
    }
    expect(asked, [for (var n = 1; n <= 15; n++) n]);
    expect(find.textContaining('Фильм 15-'), findsWidgets);
  });

  testWidgets('a page that fails is not asked again and again', (t) async {
    tv(t);
    var asked = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PagedGrid(load: (n) async {
          asked++;
          if (n > 1) throw Exception('no answer');
          return PageData(cards: _ten(n), carousel: const [], next: true);
        }),
      ),
    ));
    await t.pumpAndSettle();
    expect(asked, 2);
    expect(find.text('Не загрузилось. Ещё раз'), findsOneWidget);
  });

  testWidgets('a shelf asks for more near its end', (t) async {
    tv(t);
    var asked = 0;
    await t.pumpWidget(MaterialApp(
      home: TvHome(featured: const [], shelves: [TvShelf('Новинки на сайте', items: _ten(1), onAll: () {}, onEnd: () => asked++)]),
    ));
    await t.pump();
    for (var i = 0; i < 4; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    }
    expect(asked, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(asked, 1);
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
  });
}
