import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/models.dart';
import 'theme.dart';
import 'widgets.dart';

/// What the cards are doing.
enum DeckMode {
  /// A hand holds the liked titles in a fan.
  fan,

  /// Two hands shuffle until [Deck.five] are there, then deal them.
  shuffle,

  /// Nothing on screen.
  away,
}

/// Where a card or a hand is, in the 1600×900 of the stage. [flip]: 0 the face, 180 the back.
class _Pose {
  const _Pose(this.x, this.y, {this.turn = 0, this.flip = 0, this.size = 1, this.z = 0, this.seen = 1});
  final double x, y, turn, flip, size, z, seen;

  _Pose at({double? x, double? y, double? turn, double? flip, double? z}) =>
      _Pose(x ?? this.x, y ?? this.y, turn: turn ?? this.turn, flip: flip ?? this.flip, size: size, z: z ?? this.z, seen: seen);

  static _Pose mix(_Pose a, _Pose b, double k) {
    double m(double p, double q) => p + (q - p) * k;
    return _Pose(m(a.x, b.x), m(a.y, b.y),
        turn: m(a.turn, b.turn), flip: m(a.flip, b.flip), size: m(a.size, b.size), z: m(a.z, b.z), seen: m(a.seen, b.seen));
  }
}

/// Two huge hands and a deck of film cards: the loading screen of "Что посмотреть". They riffle
/// the deck as people do ([Riffle]), and deal the five chosen, the best one last.
/// Every card and hand is painted once and then only moved ([Flow]), so a TV keeps up.
class Deck extends StatefulWidget {
  const Deck({super.key, required this.mode, this.liked = const [], this.five, this.still = false, this.deals = true, this.onCount, this.onShown, this.onDone});
  final DeckMode mode;

  /// Of the mark on the cards, and of the picker's numbers.
  static const orange = Color(0xFFFF7A1A);

  /// Seen in the fan, and flying by while the cards are shuffled.
  final List<MediaItem> liked;

  /// The chosen, the best one first; null while they are being looked for.
  final List<MediaItem>? five;

  /// No motion: a weak TV, or asked for in the system.
  final bool still;

  /// The chosen go to their places on the stage; else the deck is just put away.
  final bool deals;

  /// The place being dealt now, 5 to 1.
  final ValueChanged<int>? onCount;

  /// The best one goes to its place: time for the words around it.
  final VoidCallback? onShown;
  final VoidCallback? onDone;

  /// Where the card of place [n] ends: its middle and its size (the card itself is 240×360).
  static (Offset, double) place(int n) => n == 1 ? (const Offset(520, 318), 1.4) : (Offset(262.0 + (n - 2) * 366, 722), .58);

  @override
  State<Deck> createState() => _DeckState();
}

class _DeckState extends State<Deck> with SingleTickerProviderStateMixin {
  static const _count = 16;

  // ms: a card of the deal.
  static const _step = 430.0;

  static const _leftOff = _Pose(-700, 1300, turn: -10), _rightOff = _Pose(2300, 1300, turn: 10);

  /// The hands at the squared deck.
  static final _leftPile = _handAt(Riffle.squared, left: true), _rightPile = _handAt(Riffle.squared);

  late final Ticker _ticker = createTicker(_tick);
  final _moved = ValueNotifier(0);
  final _cards = List.filled(_count, const _Pose(800, 1300, flip: 180));
  _Pose _left = _leftOff, _right = _rightOff;

  /// How far into a turn of the shuffle, in ms; null when the cards are not shuffled.
  double? _riffle;

  /// What goes on now: given its time in ms, false when it is over.
  bool Function(double ms)? _now;
  Duration _began = Duration.zero, _last = Duration.zero;
  List<MediaItem>? _dealt;

  @override
  void initState() {
    super.initState();
    _enter();
  }

  @override
  void didUpdateWidget(Deck old) {
    super.didUpdateWidget(old);
    if (old.mode != widget.mode) {
      _enter();
    } else if (widget.still && widget.mode == DeckMode.shuffle && widget.five != null && old.five == null) {
      // Never from inside a build.
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _deal() : null);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _moved.dispose();
    super.dispose();
  }

  void _tick(Duration t) {
    _last = t;
    final now = _now;
    if (now == null || !now((t - _began).inMicroseconds / 1000) && identical(now, _now)) {
      _now = null;
      _ticker.stop();
      _last = Duration.zero;
    }
    _moved.value++;
  }

  void _play(bool Function(double ms) what) {
    _now = what;
    _began = _last;
    if (!_ticker.isActive) {
      _began = _last = Duration.zero;
      _ticker.start();
    }
  }

  static double _ease(double k) => Curves.easeInOutCubic.transform(k.clamp(0.0, 1.0));

  /// All go from where they are to [cards], [left] and [right].
  void _glide(List<_Pose> cards, _Pose left, _Pose right, double ms, [VoidCallback? then]) {
    final from = [..._cards], l = _left, r = _right;
    void at(double k) {
      for (var i = 0; i < _count; i++) {
        final p = _Pose.mix(from[i], cards[i], k);
        _cards[i] = _Pose(p.x, p.y, turn: p.turn, flip: p.flip, size: p.size, seen: p.seen, z: cards[i].z);
      }
      _left = _Pose.mix(l, left, k);
      _right = _Pose.mix(r, right, k);
    }

    if (widget.still) {
      at(1);
      _now = null;
      _moved.value++;
      // Never from inside a build.
      if (then != null) {
        WidgetsBinding.instance
          ..addPostFrameCallback((_) => mounted ? then() : null)
          ..ensureVisualUpdate();
      }
      return;
    }
    _play((t) {
      at(_ease(t / ms));
      if (t < ms) return true;
      then?.call();
      return false;
    });
  }

  void _enter() {
    _dealt = null;
    _riffle = null;
    switch (widget.mode) {
      case DeckMode.away:
        _glide([for (final c in _cards) c.at(y: 1400)], _leftOff, _rightOff, 400);
      case DeckMode.fan:
        final n = min(5, widget.liked.length);
        _glide([
          for (var i = 0; i < _count; i++)
            if (i < n)
              _Pose(1265 + (i - (n - 1) / 2) * 66, 410 + (i - (n - 1) / 2).abs() * 20, turn: (i - (n - 1) / 2) * 11, z: i.toDouble())
            else if (n == 0 && i < 5)
              _Pose(1265 + (i - 2) * 66, 410 + (i - 2).abs() * 20, turn: (i - 2) * 11, flip: 180, z: i.toDouble())
            else
              const _Pose(1290, 470, turn: 6, flip: 180, z: -1, seen: 0),
        ], _leftOff, const _Pose(1475, 490, turn: 30, size: .95), 600);
      case DeckMode.shuffle:
        if (widget.still) {
          _glide([for (var i = 0; i < _count; i++) _pack(const _Pose(800, 540), i)], _leftPile, _rightPile, 1,
              () => widget.five != null ? _deal() : null);
        } else {
          _glide([for (var i = 0; i < _count; i++) _parted(i)], _handAt(0, left: true), _handAt(0), 600, _shuffle);
        }
    }
  }

  void _shuffle() => _play((t) {
        final at = t % Riffle.turn;
        // With the deck squared, or at rest in two hands: the cards are never caught in the air.
        if (widget.five != null && (at >= Riffle.squared && at < Riffle.parted || t >= Riffle.turn && at < 120)) {
          _gather(at);
          return true;
        }
        _riffle = at;
        _left = _handAt(at, left: true);
        _right = _handAt(at);
        for (var i = 0; i < _count; i++) {
          _cards[i] = _passed(i, at);
        }
        return true;
      });

  /// Card [i] after the deck is squared: the left hand takes it all, and the upper half flies over to the right
  /// one, each card with its film to be seen. Those of the chosen stay: no one is to know them yet.
  static _Pose _passed(int i, double t) {
    const n = _count ~/ 2;
    final half = Riffle.half(t), turn = Riffle.tilt(t);
    final left = _Pose(800 - half, 540, turn: -turn), right = _Pose(800 + half, 540, turn: turn);
    if (i >= n) {
      // The half that stays settles to where the next turn begins.
      final up = 6.4 * Riffle.flight(t, 3);
      return _pack(left.at(x: left.x + up, y: 540 - up), i - n);
    }
    final j = n - 1 - i, k = Riffle.flight(t, j);
    final from = _pack(left, i + n), to = _pack(right, j + n ~/ 2);
    if (k <= 0) return from;
    if (k >= 1) return to;
    // Thrown, it goes along at one speed, up and down as gravity has it, and turns over twice.
    final p = _Pose.mix(from, to, k);
    double over(double a) => 180 * Curves.easeInOut.transform(((k - a) / .34).clamp(0.0, 1.0));
    return p.at(y: p.y - 600 * k * (1 - k), turn: p.turn + sin(pi * k) * 9, flip: 180 + over(0) + over(.66), z: 40.0 + j);
  }

  void _gather(double at) {
    final low = widget.deals ? 180.0 : 0.0;
    _riffle = null;
    for (var i = 0; i < _count; i++) {
      _cards[i] = at < 120 ? _parted(i) : _pack(const _Pose(800, 540), i);
    }
    _glide([for (var i = 0; i < _count; i++) _pack(_Pose(800, 540 + low), i)], _leftPile.at(y: _leftPile.y + low),
        _rightPile.at(y: _rightPile.y + low), 480, _deal);
  }

  static _Pose _pack(_Pose hand, int i) => _Pose(hand.x + (i - _count / 2) * 1.6, hand.y - (i - _count / 2) * 1.6, turn: hand.turn, flip: 180, z: i.toDouble());

  /// Card [i] in one of the two packets a turn of the shuffle begins with.
  static _Pose _parted(int i) {
    final right = i >= _count ~/ 2, side = right ? 1 : -1;
    return _pack(_Pose(800 + side * Riffle.half(0), 540, turn: side * Riffle.tilt(0)), i % (_count ~/ 2) + _count ~/ 4).at(z: i.toDouble());
  }

  /// A hand at [t] ms of a turn, round its packet; near to each other, they keep their fingers from crossing.
  static _Pose _handAt(double t, {bool left = false}) =>
      _Pose(800 + (left ? -1 : 1) * max(Riffle.half(t) + 45, 116), 558 + Riffle.press(t));

  /// The last cards of the deck are the chosen: the fifth goes first, the best one last.
  void _deal() {
    final five = widget.five!;
    setState(() => _dealt = five);
    _Pose end(int i) {
      final n = _count - i;
      if (n > five.length) return const _Pose(800, 1500, flip: 180);
      final (at, size) = Deck.place(n);
      return _Pose(at.dx, at.dy, turn: n == 1 ? -2 : 0, size: size, z: n == 1 ? 60 : 50.0 + n);
    }

    if (widget.still || !widget.deals) {
      widget.onShown?.call();
      _glide([for (var i = 0; i < _count; i++) widget.deals ? end(i) : _cards[i].at(y: 1500)], _leftOff, _rightOff, 420, widget.onDone);
      return;
    }
    final from = [..._cards], l = _left, r = _right, n = five.length, hit = <int>{};
    final before = _step * (n - 1); // ms until the best one
    var shown = false;
    _play((t) {
      var over = true;
      for (var p = n; p >= 1; p--) {
        final i = _count - p, at = t - (n - p) * _step - (p == 1 ? 200 : 0);
        if (at < 0) {
          over = false;
          continue;
        }
        if (hit.add(p)) widget.onCount?.call(p);
        if (p == 1) {
          const big = _Pose(800, 430, size: 1.9, z: 90);
          final down = _ease((at - 750) / 480);
          _cards[i] = (down > 0 ? _Pose.mix(big, end(i), down) : _Pose.mix(from[i], big, _ease(at / 520))).at(z: 90);
          if (at < 1230) over = false;
          if (at >= 750 && !shown) {
            shown = true;
            widget.onShown?.call();
          }
        } else {
          final k = _ease(at / 520), c = _Pose.mix(from[i], end(i), k);
          _cards[i] = c.at(y: c.y - sin(k * pi) * 90, z: 70.0 + p);
          if (k < 1) over = false;
        }
      }
      // The right hand throws each card, then both go and take the rest of the deck along.
      final flick = t < before ? sin(t % _step / _step * pi) : 0.0, out = _ease((t - before - 250) / 600);
      _left = _Pose.mix(l, _leftOff, out);
      _right = _Pose.mix(r.at(x: r.x + flick * 120, y: r.y - flick * 36, turn: r.turn + flick * 10), _rightOff, out);
      for (var i = 0; i < _count - n; i++) {
        _cards[i] = from[i].at(y: from[i].y + out * 900);
      }
      if (over) widget.onDone?.call();
      return !over;
    });
  }

  MediaItem? _face(int i) {
    final d = _dealt ?? widget.five, n = _count - i;
    if (d != null && n <= d.length) return d[n - 1];
    return widget.liked.isEmpty ? null : widget.liked[i % widget.liked.length];
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ExcludeFocus(
          child: ExcludeSemantics(
            child: Flow(
              clipBehavior: Clip.none,
              delegate: _Mover(this),
              children: [
                for (var i = 0; i < _count; i++) ...[
                  if (_face(i) case final m?) PosterFace(m, key: ValueKey('$i ${m.url}')) else _Front(i),
                  const _Back(),
                ],
                CustomPaint(painter: _HandsPainter(this, front: false)),
                CustomPaint(painter: _RifflePainter(this)),
                CustomPaint(painter: _HandsPainter(this, front: true)),
              ],
            ),
          ),
        ),
      );
}

class _Mover extends FlowDelegate {
  _Mover(this.deck) : super(repaint: deck._moved);
  final _DeckState deck;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(i >= _DeckState._count * 2 ? const Size(1600, 900) : const Size(240, 360));

  @override
  void paintChildren(FlowPaintingContext context) {
    // Three fingers are behind the cards, the first one and the thumb before them: so a hand holds.
    const behind = _DeckState._count * 2;
    context.paintChild(behind);
    if ((deck._riffle ?? Riffle.parted) < Riffle.parted) {
      context
        ..paintChild(behind + 1)
        ..paintChild(behind + 2);
      return;
    }
    final order = [for (var i = 0; i < _DeckState._count; i++) i]..sort((a, b) {
        final z = deck._cards[a].z.compareTo(deck._cards[b].z);
        return z != 0 ? z : a - b;
      });
    for (final i in order) {
      final p = deck._cards[i];
      if (p.seen <= 0 || p.y > 1150) continue;
      final side = cos(p.flip * pi / 180);
      // Edge on, a card has no width at all.
      if (side.abs() < .02) continue;
      final m = Matrix4.translationValues(p.x, p.y, 0)
        ..rotateZ(p.turn * pi / 180)
        ..scaleByDouble(p.size * side.abs(), p.size, 1, 1)
        ..translateByDouble(-120, -180, 0, 1);
      context.paintChild(i * 2 + (side > 0 ? 0 : 1), transform: m, opacity: p.seen);
    }
    context.paintChild(behind + 2);
  }

  @override
  bool shouldRepaint(_Mover old) => old.deck != deck;
}

/// The front of a card for someone who has watched nothing yet.
class _Front extends StatelessWidget {
  const _Front(this.n);
  final int n;
  static const _signs = [
    Icons.movie_outlined, Icons.star_rounded, Icons.local_movies_outlined, Icons.favorite_rounded, //
    Icons.theaters_rounded, Icons.videocam_outlined, Icons.live_tv_rounded, Icons.play_arrow_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final color = n.isEven ? Deck.orange : K.slate, sign = _signs[n % _signs.length];
    return DecoratedBox(
      decoration: BoxDecoration(
          color: K.screen, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x55000000))),
      child: Stack(alignment: Alignment.center, children: [
        Icon(sign, size: 130, color: color),
        Positioned(left: 14, top: 14, child: Icon(sign, size: 34, color: color)),
        Positioned(right: 14, bottom: 14, child: RotatedBox(quarterTurns: 2, child: Icon(sign, size: 34, color: color))),
      ]),
    );
  }
}

/// The back of a card: Kinolet's "K" on dark stripes.
class _Back extends StatelessWidget {
  const _Back();

  @override
  Widget build(BuildContext context) => const CustomPaint(painter: _BackPainter());
}

class _BackPainter extends CustomPainter {
  const _BackPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final all = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16));
    canvas.drawRRect(all, Paint()..color = K.screen);
    final inner = RRect.fromRectAndRadius((Offset.zero & size).deflate(12), const Radius.circular(8));
    canvas
      ..save()
      ..clipRRect(inner)
      ..drawPaint(Paint()..color = K.slate);
    final stripe = Paint()
      ..color = const Color(0xFF252C40)
      ..strokeWidth = 12;
    for (var x = -size.height; x < size.width; x += 34) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), stripe);
    }
    canvas
      ..translate(size.width / 2 - 46, size.height / 2 - 34)
      ..scale(92 / 60)
      ..drawPath(
          Path()
            ..moveTo(8, 4)
            ..lineTo(19, 4)
            ..lineTo(16, 19)
            ..quadraticBezierTo(30, 4, 58, 0)
            ..quadraticBezierTo(50, 20, 27, 23)
            ..lineTo(43, 43)
            ..lineTo(29, 43)
            ..lineTo(15, 27)
            ..lineTo(12, 43)
            ..lineTo(1, 43)
            ..close(),
          Paint()..color = Deck.orange)
      ..restore()
      ..drawRRect(
          all.deflate(.5),
          Paint()
            ..color = const Color(0x55000000)
            ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_BackPainter old) => false;
}

/// One turn of the shuffle, as people do it: the first fingers bend the near corners of two packets up
/// and let the cards go one by one, left and right in turn, and each falls faster and faster; the woven halves are pushed
/// together and arched, the arch runs down from its lowest card; the deck is squared, and half of it
/// flies over to the other hand, card by card.
/// Everything follows from the time alone: gravity, a bounce that dies away, cards that slip as they land.
class Riffle {
  static const turn = 5250.0, squared = 2800.0, parted = 3050.0;
  static const _bent = 450.0, _pushed = 1500.0, _arched = 1700.0, _runs = 1960.0, _together = 2420.0;

  /// In each packet.
  static const cards = 13;
  static const _w = 240.0, _h = 360.0;

  static double _part(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
  static double _ease(double t, double a, double b) => Curves.easeInOut.transform(_part(t, a, b));

  /// From the middle of the deck to that of a packet.
  static double half(double t) =>
      160 - 62 * _ease(t, 0, _bent) - 32 * _ease(t, _pushed, _arched) - 66 * _ease(t, _together, squared - 40) +
      265 * _ease(t, parted, parted + 400) - 105 * _ease(t, turn - 420, turn);

  /// How far card [n] of those that fly from the left hand to the right one is, 0 to 1.
  static double flight(double t, int n) => _part(t, parted + 330 + n * 130, parted + 330 + n * 130 + 520);

  /// The packets meet with their near corners, in degrees.
  static double tilt(double t) => 6 * min(1, half(t) / 98);

  /// What is left of a height [ms] after it was let go: it falls faster and faster, lands after [whole] and
  /// bounces twice, lower each time.
  static double fall(double ms, [double whole = 130]) {
    final x = ms / whole;
    if (x <= 0) return 1;
    if (x < 1) return 1 - x * x;
    if (x < 1.9) return .05 * sin(pi * (x - 1) / .9);
    return x < 2.5 ? .015 * sin(pi * (x - 1.9) / .6) : 0;
  }

  /// A spring struck [ms] ago: it swings, less and less.
  static double _swing(double ms, double period, double fades) => ms <= 0 ? 0 : sin(2 * pi * ms / period) * exp(-ms / fades);

  /// The hands go down with what they press, and the squared deck is knocked on the table.
  static double press(double t) => 14 * sin(pi * _part(t, _pushed, _runs)) + 20 * _swing(t - squared + 70, 190, 80);

  /// When card [k] of a packet, counted from below, leaves the thumb: slowly at first, then in a run. No hand is a clock.
  static double leaves(int k, bool right) {
    final n = (k * 2 + (right ? 1 : 0)) / (cards * 2 - 1);
    return _bent + 60 + 920 * (1.35 * n - .35 * n * n) + 9 * sin(k * 2.4 + (right ? 1.3 : 0));
  }

  /// The push each card gives the hand as it goes, added up.
  static double _kicks(double t, bool right) {
    var sum = 0.0;
    for (var k = 0; k < cards; k++) {
      final ms = t - leaves(k, right);
      if (ms > 0 && ms < 260) sum += _swing(ms, 120, 55);
    }
    return sum;
  }

  /// How high the inner edge of that card is. Bent further than it is held, it comes back a little.
  static double lift(double t, int k, bool right) {
    final up = Curves.easeOutBack.transform(_part(t, 120, _bent)) * (46 + k * 4.5);
    return up * fall(t - leaves(k, right));
  }

  /// The height of the arch for card [n] of the whole deck, from below: it springs up, and runs down like rain.
  static double arch(double t, int n) =>
      66 * _ease(t, _arched, _runs - 50) * fall(t - _runs - n * 11, 150);

  /// How far the corner is still held up, 1 to 0.
  static double _held(double t) =>
      Curves.easeOutBack.transform(_part(t, 120, _bent)) * (1 - _ease(t, leaves(cards - 4, false), leaves(cards - 1, true) + 90));

  /// The first finger, in degrees: 0 with the corner bent up, closer to the cards without it. Every card that goes
  /// kicks it, and it taps the squared deck.
  static double finger(double t, bool right) =>
      4 + 9 * (1 - _held(t)) + .6 * _kicks(t, right) + 5 * sin(pi * _part(t, squared + 20, squared + 230));

  /// The thumb, in degrees: it presses the near edge, and lifts for the arch to run down.
  static double thumb(double t, bool right) =>
      -4 * _held(t) - .3 * _kicks(t, right) + 9 * _ease(t, _arched, _runs - 50) * (1 - _ease(t, _runs, _together));

  /// Where the point [u], [v] (0 to 1 over the card) of card [k] is on the stage, and how light it is there.
  static (Offset, double) point(double t, int k, bool right, double u, double v) {
    final side = right ? 1 : -1, n = cards * 2, woven = k * 2 + (right ? 1 : 0), since = t - leaves(k, right);
    // The far corner is bent up, the near edge is under the thumb.
    final raised = lift(t, k, right) * (1 - .2 * v), hill = arch(t, woven);
    // From the outer edge, which the fingers hold, to the inner one.
    final out = right ? 1 - u : u;
    final long = _w * out - 2 * raised * raised / (3 * _w) * out * out * out;
    // On the air under it a card slips as it lands; the hands put the deck straight.
    final loose = _part(since, 60, 180) * (1 - _ease(t, _together, squared - 70)), slip = sin(k * 12.9 + (right ? 2 : 0));
    final x = side * (_w / 2 - long) + loose * slip * 3, y = (v - .5) * _h + loose * cos(k * 7.3 + (right ? 1 : 0)) * 3;
    final a = (side * tilt(t) + loose * slip * .6) * pi / 180;
    // In its packet, then in the woven deck: the pile keeps its thickness.
    final slot = _mix(k + cards / 2, woven, _part(since, 0, 130));
    final pile = (slot - n / 2) * 25.6 / n;
    var at = Offset(800 + side * half(t) + x * cos(a) - y * sin(a) + pile, 540 + x * sin(a) + y * cos(a) - pile);
    final reach = half(t) + _w / 2, off = ((at.dx - 800) / reach).clamp(-1.0, 1.0);
    final high = raised * out * out + hill * (1 - off * off);
    // Arched, the cards take less room.
    at = Offset(800 + (at.dx - 800) * (1 - hill / 1100), at.dy);
    // Seen a little from the front, and what is nearer is larger.
    at = Offset(800 + (at.dx - 800) * (1 + high / 2600), at.dy - high * .62);
    final slope = -side * 2 * raised * out / _w - 2 * hill * off / reach;
    return (at, (1 - .32 * max(0, -slope) - .12 * max(0, slope)).clamp(.7, 1.0));
  }

  static double _mix(num a, num b, double k) => a + (b - a) * k;
}

/// The backs of the cards while they are shuffled, each bent as it is.
class _RifflePainter extends CustomPainter {
  _RifflePainter(this.deck) : super(repaint: deck._moved);
  final _DeckState deck;
  static const _bends = 8, _rows = 2, _edge = 2.0;
  static ui.Image? _back;

  /// The net a card is bent by: two triangles for each of its squares.
  static final _net = [
    for (var i = 0; i < _bends; i++)
      for (var j = 0; j < _rows; j++)
        for (final (a, b) in const [(0, 0), (1, 0), (0, 1), (1, 0), (1, 1), (0, 1)]) (i + a) * (_rows + 1) + j + b,
  ];

  /// One card's back, twice as large, with a clear edge: drawn bent it stays smooth.
  static ui.Image _card() {
    final r = ui.PictureRecorder(), c = Canvas(r)..scale(2);
    c.translate(_edge, _edge);
    const _BackPainter().paint(c, const Size(240, 360));
    return r.endRecording().toImageSync(488, 728);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = deck._riffle;
    if (t == null) return;
    final back = _back ??= _card();
    final paint = Paint()
      ..shader = ui.ImageShader(back, TileMode.clamp, TileMode.clamp, Matrix4.identity().storage, filterQuality: FilterQuality.medium);
    final order = [
      for (var k = 0; k < Riffle.cards; k++) ...[(k, false), (k, true)],
    ];
    // Those still on the thumbs are above all that have fallen.
    bool held((int, bool) c) => t < Riffle.leaves(c.$1, c.$2);
    for (final (k, right) in [...order.where((c) => !held(c)), ...order.where(held)]) {
      final points = <Offset>[], on = <Offset>[], light = <Color>[];
      for (var i = 0; i <= _bends; i++) {
        for (var j = 0; j <= _rows; j++) {
          final v = j / _rows;
          final (at, shade) = Riffle.point(t, k, right, i / _bends, v);
          points.add(at);
          on.add(Offset(488 * i / _bends, 728 * v));
          light.add(Color.from(alpha: 1, red: shade, green: shade, blue: shade));
        }
      }
      canvas.drawVertices(ui.Vertices(VertexMode.triangles, points, textureCoordinates: on, colors: light, indices: _net),
          BlendMode.modulate, paint);
    }
    // The air the falling cards move: short bows over them, each side in its turn.
    for (final (from, to, n) in [(Riffle.leaves(1, false), Riffle.leaves(Riffle.cards - 1, true), 5), (Riffle._runs, Riffle._together, 2)]) {
      if (t <= from || t >= to) continue;
      final at = (t - from) / (to - from) * n, k = at % 1, side = at.floor().isEven ? -1 : 1, seen = sin(pi * k);
      for (final (x, y, long) in const [(232.0, 262.0, 74.0), (270.0, 282.0, 48.0)]) {
        final a = Offset(800 + side * (x + 14 * k), y + 26 * k - long / 2), b = a + Offset(side * long * .55, long);
        _Ink.pen(canvas, a, (a + b) / 2 + Offset(side * 10, -8), b, 2.4 * seen, K.screen.withValues(alpha: .75 * seen));
      }
    }
    // The knock of the squared deck, as it is drawn: short strokes that fly apart.
    final knock = Riffle._part(t, Riffle.squared - 40, Riffle.squared + 170);
    if (knock <= 0 || knock >= 1) return;
    for (var i = 0; i < 5; i++) {
      final way = Offset.fromDirection(-pi * .75 + i * pi / 8), from = const Offset(800, 500) + Offset(way.dx * 190, way.dy * 220);
      _Ink.pen(canvas, from + way * (70 * knock), from + way * (90 * knock + 14), from + way * (78 * knock + 52 * (1 - knock) + 4), 3.6 * (1 - knock), K.screen);
    }
  }

  @override
  bool shouldRepaint(_RifflePainter old) => old.deck != deck;
}

/// The ink and the tones the hands are drawn with, as in an anime.
abstract final class _Ink {
  static const ink = Color(0xFF5B2C1F), base = Color(0xFFF7D9BE), dark = Color(0xFFDDA286), nail = Color(0xFFF3C3AD);

  static Paint line(double w, [Color c = ink]) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  static Paint fill(Color c) => Paint()..color = c;

  /// On through the points of [l], softly.
  static void smooth(Path p, List<Offset> l) {
    for (var i = 0; i < l.length - 1; i++) {
      final before = l[max(0, i - 1)], a = l[i], b = l[i + 1], after = l[min(l.length - 1, i + 2)];
      final c = a + (b - before) / 6, d = b - (after - a) / 6;
      p.cubicTo(c.dx, c.dy, d.dx, d.dy, b.dx, b.dy);
    }
  }

  static Path curve(List<Offset> l) {
    final p = Path()..moveTo(l.first.dx, l.first.dy);
    smooth(p, l);
    return p;
  }

  /// A stroke of a pen: thick in the middle, nothing at its ends.
  static void pen(Canvas c, Offset a, Offset by, Offset b, double w, [Color color = ink]) {
    final n = (b - a) / (b - a).distance * w, side = Offset(-n.dy, n.dx), on = by + side, under = by - side;
    c.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..quadraticBezierTo(on.dx, on.dy, b.dx, b.dy)
          ..quadraticBezierTo(under.dx, under.dy, a.dx, a.dy),
        fill(color));
  }
}

/// A left hand that holds a packet of cards, seen from above: the first finger reaches over its far corner, the
/// thumb lies along its near edge, three fingers are behind. One skin: its points turn round the joints, so
/// nothing comes apart when a finger moves. The right hand is its mirror.
class Hand {
  Hand(this.finger, this.thumb);

  /// How far the first finger and the thumb are turned, in degrees.
  final double finger, thumb;

  /// What the hand holds is round this point.
  static const middle = Offset(370, 400);
  static const _knuckle = Offset(236, 345), _joint = Offset(305, 240), _root = Offset(240, 600);

  static Offset _round(Offset p, Offset at, double degrees) {
    final a = degrees * pi / 180, d = p - at;
    return at + Offset(d.dx * cos(a) - d.dy * sin(a), d.dx * sin(a) + d.dy * cos(a));
  }

  /// How far [p] is from a joint towards what it moves: the skin over the joint goes along only in part.
  static double _along(Offset p, Offset at, Offset way, double soft) {
    final d = p - at;
    return Curves.easeInOut.transform(((d.dx * way.dx + d.dy * way.dy) / soft).clamp(0.0, 1.0));
  }

  Offset _at(double x, double y) {
    var p = Offset(x, y);
    if (y > 525) return _round(p, _root, thumb * _along(p, _root, const Offset(.98, -.2), 90));
    final low = _along(p, _knuckle, const Offset(.55, -.83), 90), high = _along(p, _joint, const Offset(.75, -.66), 40);
    p = _round(p, _joint, finger * .7 * high);
    return _round(p, _knuckle, finger * .6 * low);
  }

  List<Offset> _all(List<(double, double)> l) => [for (final (x, y) in l) _at(x, y)];
  void _pen(Canvas c, (double, double) a, (double, double) by, (double, double) b, double w, [Color color = _Ink.ink]) =>
      _Ink.pen(c, _at(a.$1, a.$2), _at(by.$1, by.$2), _at(b.$1, b.$2), w, color);

  Path _area(List<(double, double)> l) => _Ink.curve(_all(l))..close();

  // From the arm over the back of the hand and the first finger down to the web of the thumb.
  static const _upper = [
    (-180.0, 862.0), (-60.0, 704.0), (0.0, 626.0), (44.0, 572.0), (84.0, 512.0), (122.0, 448.0), (150.0, 398.0), //
    (166.0, 366.0), (188.0, 344.0), (214.0, 316.0), (240.0, 276.0), (262.0, 240.0), (280.0, 221.0), (308.0, 203.0), //
    (346.0, 177.0), (384.0, 146.0), (410.0, 126.0), (430.0, 118.0), (441.0, 125.0), (441.0, 142.0), (424.0, 172.0), //
    (396.0, 203.0), (362.0, 232.0), (340.0, 251.0), (327.0, 276.0), (313.0, 316.0), (298.0, 350.0), (278.0, 378.0), //
    (265.0, 410.0), (262.0, 450.0), (268.0, 492.0), (280.0, 522.0), (297.0, 544.0), //
  ];

  // And from there round the thumb back to the arm.
  static const _lower = [
    (297.0, 544.0), (326.0, 548.0), (354.0, 541.0), (384.0, 535.0), (416.0, 537.0), (438.0, 547.0), (446.0, 564.0), //
    (440.0, 582.0), (420.0, 592.0), (392.0, 592.0), (362.0, 600.0), (330.0, 614.0), (292.0, 627.0), (256.0, 648.0), //
    (212.0, 668.0), (168.0, 676.0), (142.0, 698.0), (108.0, 744.0), (48.0, 824.0), (-72.0, 984.0), //
  ];

  /// The first finger, the thumb and the back of the hand.
  void front(Canvas c) {
    final upper = _all(_upper), lower = _all(_lower), skin = _Ink.curve(upper);
    _Ink.smooth(skin, lower);
    skin.close();
    c
      ..drawPath(
          skin,
          Paint()
            ..shader = ui.Gradient.linear(const Offset(150, 380), const Offset(300, 660),
                const [Color(0xFFFCE6D0), _Ink.base, Color(0xFFF0C6A6)], const [0, .55, 1]))
      ..save()
      ..clipPath(skin);
    final soft = _Ink.fill(_Ink.dark.withValues(alpha: .38)), dark = _Ink.fill(_Ink.dark.withValues(alpha: .8));
    // Away from the light, two tones, the darker one narrow: the inner side of the first finger and of the palm.
    c
      ..drawPath(
          _area(const [
            (446, 124), (424, 172), (396, 203), (362, 232), (340, 251), (327, 276), (313, 316), (298, 350), (278, 378), (265, 410), //
            (262, 450), (268, 492), (297, 546), (262, 530), (238, 486), (230, 430), (244, 380), (272, 338), (290, 290), (306, 252), //
            (332, 226), (372, 196), (410, 160), (428, 132), //
          ]),
          soft)
      ..drawPath(
          _area(const [
            (444, 138), (424, 174), (396, 205), (362, 234), (340, 253), (327, 278), (313, 318), (298, 352), (278, 380), (265, 412), //
            (262, 450), (268, 492), (300, 548), (270, 520), (252, 478), (249, 430), (258, 392), (282, 352), (302, 308), (316, 266), //
            (334, 242), (374, 208), (412, 172), //
          ]),
          dark)
      // The lower side of the thumb, its ball and the wrist.
      ..drawPath(
          _area(const [
            (446, 570), (420, 594), (392, 594), (362, 602), (330, 616), (292, 629), (256, 650), (212, 670), (168, 678), (142, 700), //
            (108, 746), (48, 826), (-72, 986), (-118, 950), (10, 782), (76, 694), (122, 648), (180, 634), (246, 610), (310, 590), //
            (366, 578), (420, 576), //
          ]),
          soft)
      ..drawPath(
          _area(const [
            (444, 580), (420, 594), (392, 594), (362, 602), (330, 616), (292, 629), (256, 650), (212, 670), (168, 678), (142, 700), //
            (108, 746), (48, 826), (-72, 986), (-90, 972), (34, 806), (96, 722), (136, 678), (176, 660), (248, 634), (316, 606), //
            (372, 589), (416, 586), //
          ]),
          dark);
    // The hollows between the sinews, and the knuckles they come from.
    _pen(c, (196, 352), (182, 372), (164, 424), 10, _Ink.dark.withValues(alpha: .5));
    _pen(c, (226, 348), (214, 380), (202, 436), 11, _Ink.dark.withValues(alpha: .45));
    _pen(c, (252, 556), (214, 560), (168, 594), 9, _Ink.dark.withValues(alpha: .3));
    // The light on the upper side.
    const light = Color(0xB3FFF6EC);
    _pen(c, (284, 232), (254, 268), (230, 316), 7, light);
    _pen(c, (316, 207), (352, 184), (392, 151), 5, light);
    _pen(c, (318, 558), (350, 552), (384, 546), 6, light);
    c.restore();

    // The nails.
    void nail(List<(double, double)> l, (double, double) a, (double, double) b) {
      final shape = _area(l);
      c
        ..drawPath(shape, _Ink.fill(_Ink.nail))
        ..drawPath(shape, _Ink.line(1.6, _Ink.ink.withValues(alpha: .75)))
        ..drawLine(_at(a.$1, a.$2), _at(b.$1, b.$2), _Ink.line(3, const Color(0xCCFFF3EA)));
    }

    nail(const [(393, 146), (402, 133), (418, 124), (434, 121), (432, 129), (416, 141), (400, 150)], (404, 139), (420, 129));
    nail(const [(396, 560), (404, 554), (424, 553), (439, 557), (441, 568), (438, 579), (422, 584), (402, 585), (395, 577)],
        (402, 562), (402, 574));
    // Creases at the joints, a flick of the pen each.
    _pen(c, (277, 232), (287, 236), (292, 247), 1.6);
    _pen(c, (272, 240), (281, 245), (285, 256), 1.3);
    _pen(c, (370, 166), (377, 170), (380, 178), 1.2);
    _pen(c, (343, 560), (350, 573), (345, 588), 1.5);
    _pen(c, (352, 562), (358, 573), (354, 585), 1.3);
    _pen(c, (190, 360), (180, 374), (172, 394), 1.7);
    _pen(c, (222, 352), (214, 368), (208, 390), 1.5);
    _pen(c, (297, 544), (278, 538), (262, 520), 2.2);
    _pen(c, (168, 676), (158, 664), (154, 652), 1.8);
    c
      ..drawPath(_Ink.curve(upper), _Ink.line(3.6))
      ..drawPath(_Ink.curve(lower), _Ink.line(3.6));
    _sleeve(c);
  }

  static void _sleeve(Canvas c) {
    c
      ..save()
      ..translate(-44, 804)
      ..rotate(126.6 * pi / 180);
    const cuff = Rect.fromLTWH(-6, -98, 66, 196);
    c
      ..drawRect(const Rect.fromLTWH(44, -110, 900, 220), _Ink.fill(const Color(0xFF2A3350)))
      ..drawRect(const Rect.fromLTWH(44, -110, 900, 70), _Ink.fill(const Color(0xFF1D2439)))
      ..drawRect(const Rect.fromLTWH(44, -110, 900, 220), _Ink.line(3.6, const Color(0xFF0E1220)))
      ..drawRRect(RRect.fromRectAndRadius(cuff, const Radius.circular(12)), _Ink.fill(K.screen))
      ..drawRect(const Rect.fromLTWH(-4, -94, 62, 52), _Ink.fill(const Color(0x33000000)))
      ..drawRRect(RRect.fromRectAndRadius(cuff, const Radius.circular(12)), _Ink.line(3.6))
      ..restore();
  }

  // The three fingers behind: their upper sides, round the tips, and back. The nearest one is the last.
  static const _behind = [
    [
      (205.0, 452.0), (262.0, 428.0), (296.0, 404.0), (322.0, 392.0), (352.0, 390.0), (388.0, 400.0), (412.0, 414.0), (414.0, 428.0), //
      (400.0, 434.0), (372.0, 426.0), (346.0, 424.0), (328.0, 436.0), (300.0, 474.0), (266.0, 500.0), (210.0, 520.0), //
    ],
    [
      (205.0, 420.0), (266.0, 376.0), (306.0, 336.0), (336.0, 318.0), (366.0, 313.0), (404.0, 322.0), (438.0, 340.0), (444.0, 356.0), //
      (428.0, 364.0), (396.0, 354.0), (366.0, 352.0), (344.0, 366.0), (314.0, 408.0), (272.0, 446.0), (210.0, 480.0), //
    ],
    [
      (225.0, 390.0), (282.0, 330.0), (316.0, 276.0), (344.0, 256.0), (378.0, 251.0), (416.0, 259.0), (454.0, 278.0), (464.0, 294.0), //
      (450.0, 306.0), (414.0, 297.0), (382.0, 297.0), (356.0, 310.0), (330.0, 350.0), (284.0, 398.0), (225.0, 450.0), //
    ],
  ];

  void back(Canvas c) {
    for (final l in _behind) {
      // They follow the first one a little.
      final p = [for (final (x, y) in l) _round(Offset(x, y), const Offset(272, 400), finger * .25)];
      final shape = _Ink.curve(p)..close();
      c
        ..drawPath(shape, _Ink.fill(const Color(0xFFF0C5A7)))
        ..save()
        ..clipPath(shape)
        ..drawPath(_Ink.curve(p.sublist(8)), _Ink.line(24, _Ink.dark.withValues(alpha: .85)))
        // In the shadow of the hand.
        ..drawPath(_Ink.curve([p.first, p.last]), _Ink.line(70, _Ink.dark.withValues(alpha: .6)))
        ..restore()
        ..drawPath(shape, _Ink.line(3.4));
      _Ink.pen(c, p[3] + const Offset(4, 4), p[3] + const Offset(12, 9), p[3] + const Offset(14, 20), 1.4);
    }
  }
}

/// Both hands where the deck has them, before the cards or behind them.
class _HandsPainter extends CustomPainter {
  _HandsPainter(this.deck, {required this.front}) : super(repaint: deck._moved);
  final _DeckState deck;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    final t = deck._riffle ?? Riffle.squared;
    for (final (right, p) in [(false, deck._left), (true, deck._right)]) {
      if (p.y > 1250) continue;
      canvas
        ..save()
        ..translate(p.x, p.y)
        ..rotate(p.turn * pi / 180)
        ..scale(right ? -1.05 * p.size : 1.05 * p.size, 1.05 * p.size)
        ..translate(-Hand.middle.dx, -Hand.middle.dy);
      final hand = Hand(Riffle.finger(t, right), Riffle.thumb(t, right));
      front ? hand.front(canvas) : hand.back(canvas);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_HandsPainter old) => old.deck != deck || old.front != front;
}
