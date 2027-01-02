import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kinolet/core/imdb.dart';
import 'package:kinolet/core/models.dart';
import 'package:kinolet/core/site.dart';
import 'package:kinolet/ui/art.dart';
import 'package:kinolet/ui/sample_art.dart';
import 'package:kinolet/ui/trailer.dart';
import 'package:kinolet/ui/widgets.dart';

MediaItem _film(int n) => MediaItem(
    url: '${SiteClient.base}/$n-film.html', title: 'Фильм $n', poster: '${SiteClient.base}/uploads/$n.jpg', thumb: '${SiteClient.base}/uploads/$n-s.jpg');

Widget _page(Widget child) => MaterialApp(home: Center(child: SizedBox(width: 200, height: 300, child: child)));

/// The links asked for on the page.
List<String> _asked(WidgetTester t) => [
      for (final i in t.widgetList<Image>(find.byType(Image)))
        switch (i.image) {
          final ResizeImage r => (r.imageProvider as NetworkImage).url,
          final NetworkImage n => n.url,
          _ => '',
        },
    ];

void main() {
  testWidgets('a cover is a drawn one until the base answers, never the site\'s first', (t) async {
    final m = _film(1);
    await t.pumpWidget(_page(Cover(m)));
    expect(find.byType(SampleArt), findsOneWidget);
    expect(_asked(t), isEmpty);

    Imdb.shared.note(m.url, '7.5', poster: 'https://m.media-amazon.com/images/M/abc@._V1_.jpg', id: 'tt1');
    await t.pump();
    expect(_asked(t).single, contains('media-amazon.com'));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the site\'s own when the base has none, or does not answer', (t) async {
    final none = _film(2), silent = _film(3);
    await t.pumpWidget(_page(Cover(none)));
    Imdb.shared.note(none.url, '', poster: '', id: '');
    await t.pump();
    expect(_asked(t).single, contains('/2'));

    await t.pumpWidget(_page(Cover(silent)));
    await t.pump();
    expect(_asked(t), isEmpty);
    await t.pump(Cover.patience + const Duration(seconds: 1));
    expect(_asked(t).single, contains('/3'));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  });

  testWidgets('every drawn cover can be drawn, upright and wide', (t) async {
    for (var i = 0; i < 12; i++) {
      final title = String.fromCharCode(0x410 + i);
      await t.pumpWidget(MaterialApp(
          home: Column(children: [
        SizedBox(width: 100, height: 150, child: SampleArt(title)),
        SizedBox(width: 400, height: 200, child: SampleArt(title)),
      ])));
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('back to the picture that still fades out', (t) async {
    for (final n in [4, 5, 4, 5, 4]) {
      await t.pumpWidget(MaterialApp(home: Backdrop.of(_film(n))));
      await t.pump(const Duration(milliseconds: 270));
      expect(t.takeException(), isNull);
    }
    await t.pumpAndSettle();
  });

  test('the drawn shapes', () {
    expect(scenePath('M10 20H30V40Z').getBounds(), const Rect.fromLTRB(10, 20, 30, 40));
    expect(scenePath('O50 50 10').getBounds(), const Rect.fromLTRB(40, 40, 60, 60));
  });

  test('the trailer: no controls, no subtitles', () {
    final page = Trailer.page(['abcdefghijk']);
    expect(page, allOf(contains('controls:0'), contains('cc_load_policy:0'), contains("unloadModule('captions')")));
  });
}
