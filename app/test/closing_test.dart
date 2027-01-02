import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kinolet/core/library.dart';
import 'package:kinolet/core/models.dart';

/// Like the player: it keeps the place when it goes.
class _Player extends StatefulWidget {
  const _Player();

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  @override
  void dispose() {
    final episode = Episode(season: 0, number: '1', title: 'Фильм', sources: const []);
    onceDrawn(() => WatchHistory.shared.record(film, episode, 600, 6000, force: true));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

final film = MediaItem(url: 'https://example.test/1', title: 'Фильм');

void main() {
  testWidgets('the screen under the player shows the place it was closed at', (t) async {
    Widget app(bool playing) => MaterialApp(
          home: Column(children: [
            ListenableBuilder(
              listenable: WatchHistory.shared,
              builder: (_, _) => Text('${WatchHistory.shared.entry(film.url)?.position.round()}'),
            ),
            if (playing) const _Player(),
          ]),
        );
    await t.pumpWidget(app(true));
    expect(find.text('null'), findsOneWidget);
    await t.pumpWidget(app(false));
    expect(t.takeException(), isNull);
    await t.pump();
    expect(find.text('600'), findsOneWidget);
  });
}
