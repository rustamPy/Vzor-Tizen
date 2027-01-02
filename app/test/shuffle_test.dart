import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kinolet/core/models.dart';
import 'package:kinolet/ui/shuffle.dart';

void main() {
  /// Every card's four corners at [t].
  List<Offset> corners(double t) => [
        for (var k = 0; k < Riffle.cards; k++)
          for (final right in [false, true])
            for (final (u, v) in const [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)]) Riffle.point(t, k, right, u, v).$1,
      ];

  test('a card that is let go falls faster and faster, bounces lower, and lies still', () {
    final fell = [for (var ms = 0.0; ms <= 130; ms += 32.5) Riffle.fall(ms)];
    for (var i = 2; i < fell.length; i++) {
      expect(fell[i - 1] - fell[i], greaterThan(fell[i - 2] - fell[i - 1]));
    }
    final first = Riffle.fall(130 * 1.45), second = Riffle.fall(130 * 2.2);
    expect(first, greaterThan(second));
    expect(second, greaterThan(0));
    expect(Riffle.fall(400), 0);
  });

  test('the cards fall left and right in turn, and all lie before the bridge', () {
    final order = [for (var k = 0; k < Riffle.cards; k++) ...[Riffle.leaves(k, false), Riffle.leaves(k, true)]];
    expect(order, [...order]..sort());
    expect(Riffle.lift(1800, Riffle.cards - 1, true), 0);
  });

  test('no card jumps while it is bent, falls and is squared', () {
    var before = corners(0);
    for (var t = 0.0; t < Riffle.parted; t += 4) {
      final now = corners(t);
      for (final (i, c) in now.indexed) {
        expect((c - before[i]).distance, lessThan(24), reason: 'at $t');
      }
      before = now;
    }
  });

  test('the cards pass from hand to hand one after another, and all are over before the hands meet', () {
    for (var n = 1; n < 8; n++) {
      expect(Riffle.flight(3800, n), lessThanOrEqualTo(Riffle.flight(3800, n - 1)));
    }
    expect(Riffle.flight(Riffle.parted, 0), 0);
    expect(Riffle.flight(Riffle.turn - 300, 7), 1);
    expect(Riffle.half(Riffle.turn), closeTo(Riffle.half(0), .01));
  });

  testWidgets('the cards are dealt once the five are there, whenever they come', (t) async {
    for (final wait in [300, 2500, 3600]) {
      var done = false;
      Widget deck(List<MediaItem>? five) => MaterialApp(
          home: Center(child: FittedBox(child: SizedBox(width: 1600, height: 900, child: Deck(key: ValueKey(wait), mode: DeckMode.shuffle, five: five, onDone: () => done = true)))));
      await t.pumpWidget(deck(null));
      for (var ms = 0; ms < wait; ms += 50) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.pumpWidget(deck([for (var i = 0; i < 5; i++) MediaItem(url: 'https://example.test/$i', title: 'Фильм $i')]));
      for (var ms = 0; ms < 9000 && !done; ms += 50) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(done, isTrue, reason: '$wait');
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  });
}
