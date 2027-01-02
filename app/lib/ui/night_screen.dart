import 'dart:async';

import 'package:flutter/material.dart';

import '../core/imdb.dart';
import '../core/models.dart';
import '../core/night.dart';
import '../core/party.dart';
import '../core/profile.dart';
import '../core/tizen.dart';
import '../main.dart' show navKey;
import 'art.dart';
import 'avatar.dart';
import 'party_ui.dart';
import 'player_host.dart';
import 'stage.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opens movie night, unless it is on the screen already (a friend's room was joined from it).
void openNight() {
  if (_NightScreenState.shown > 0) return;
  navKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => const NightScreen()));
}

/// Friends choose a film: each says "want" or "pass" on their own device, the first one all want is it.
class NightScreen extends StatefulWidget {
  const NightScreen({super.key});

  @override
  State<NightScreen> createState() => _NightScreenState();
}

class _NightScreenState extends State<NightScreen> {
  static int shown = 0;
  final night = MovieNight.shared, party = WatchParty.shared;
  final _yes = FocusNode(debugLabel: 'want');
  String _turn = '';

  @override
  void initState() {
    super.initState();
    shown++;
    PlayerHost.showing.addListener(_film);
    night.addListener(_changed);
  }

  @override
  void dispose() {
    shown--;
    PlayerHost.showing.removeListener(_film);
    night.removeListener(_changed);
    _yes.dispose();
    // Left without a film: out of the room, the others need not wait.
    if (night.active) {
      night.end();
      if (!PlayerHost.active) party.leave();
    }
    super.dispose();
  }

  /// The next film: the remote is on "want" again.
  void _changed() {
    final t = '${night.film?.url}${night.over}';
    if (t == _turn) return;
    _turn = t;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !night.over && night.active) _yes.requestFocus();
    });
  }

  /// The chosen film opens above: there is nothing to choose any more.
  void _film() {
    if (!PlayerHost.showing.value || !night.over) return;
    night.end(film: true);
    final route = ModalRoute.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
    });
  }

  void _start() {
    final films = MovieNight.pick();
    if (films.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Не из чего выбирать: главная ещё не загрузилась')));
      return;
    }
    unawaited(night.start(films));
  }

  void _begin() => PlayerHost.open(PartyLoader(state: night.begin()));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([night, party, Imdb.shared]),
        builder: (context, _) {
          final m = night.match;
          return Stage(
            wide: (context, w) => m != null
                ? _matchWide(m, w)
                : night.nobody
                    ? _middle(_nobody(25))
                    : night.film == null
                        ? _middle(_hello(25))
                        : _voteWide(night.film!, w),
            narrow: (context) => m != null
                ? _matchNarrow(m)
                : night.nobody
                    ? _nobody(16)
                    : night.film == null
                        ? _hello(16)
                        : _voteNarrow(night.film!),
          );
        },
      );

  Widget _middle(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 110),
        child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 900, child: child)),
      );

  Widget _hello(double size) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('Киновечер', style: K.hero.copyWith(fontSize: size * 5)),
        SizedBox(height: size),
        Text(
            'Семь фильмов по очереди. Каждый у себя на экране говорит «Хочу» или «Мимо». '
            'Первый, который хотят все, и будет на вечер.',
            style: K.body.copyWith(fontSize: size * 1.1)),
        SizedBox(height: size * 1.6),
        Wrap(spacing: size * .7, runSpacing: size * .6, children: [
          StageButton('Собрать друзей', _start, first: true, size: size),
          StageButton('Войти по коду', () => joinPartyDialog(context), size: size, quiet: true),
        ]),
      ]);

  Widget _nobody(double size) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('Мимо все семь', style: K.hero.copyWith(fontSize: size * 4.4)),
        SizedBox(height: size),
        Text(night.host ? 'Бывает. Вот ещё семь?' : 'Бывает. Ждём, пока раздадут ещё семь.', style: K.body.copyWith(fontSize: size * 1.1)),
        SizedBox(height: size * 1.6),
        if (night.host) StageButton('Ещё семь', () => night.again(MovieNight.pick()), first: true, size: size),
      ]);

  /// What is to be done now, for the one looking.
  String get _say {
    if (night.voters.length < 2) return 'Ждём друзей. Пусть введут код ${party.code}: Профиль, «Смотреть вместе».';
    if (night.open) return night.voters.every((id) => night.voted(id) == true) ? 'Хотят все!' : 'Не сошлись, следующий…';
    return night.mine ? 'Ждём остальных' : 'Берём этот?';
  }

  List<Widget> _buttons(double size) => [
        StageButton('Хочу', night.mine ? null : () => night.vote(true), first: true, size: size, node: _yes),
        StageButton('Мимо', night.mine ? null : () => night.vote(false), size: size, quiet: true),
        if (night.host && night.mine && !night.open && night.voters.length > 1) StageButton('Не ждать', night.go, size: size, quiet: true),
      ];

  Widget _seat(String id, double size) {
    final me = id == party.me, m = party.members[id], v = night.voted(id);
    // What others said is turned up when all have: nobody votes after somebody.
    final (word, color) = switch (v) {
      null => ('думает', K.muted),
      _ when !night.open && !me => ('готово', K.screen),
      true => ('хочет', orange),
      false => ('мимо', K.faint),
    };
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: EdgeInsets.all(size * .07),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: v == null ? K.slate : color, width: size * .05)),
        child: me
            ? Avatar.mine(size: size)
            : Avatar(avatar: m?.avatar ?? '', nick: m?.name ?? '', uid: m?.uid ?? '', size: size),
      ),
      SizedBox(height: size * .12),
      SizedBox(
        width: size * 1.7,
        child: Text(me ? (Profile.shared.nick.isEmpty ? 'Ты' : Profile.shared.nick) : m?.name ?? '',
            maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: K.label.copyWith(fontSize: size * .25)),
      ),
      Text(word, style: K.label.copyWith(fontSize: size * .23, color: color)),
    ]);
  }

  Widget _code(double size) => Container(
        padding: EdgeInsets.symmetric(horizontal: size * .8, vertical: size * .4),
        decoration: BoxDecoration(color: K.slate, borderRadius: BorderRadius.circular(size * .4)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Код', style: K.label.copyWith(fontSize: size * .7, color: K.muted)),
          SizedBox(width: size * .5),
          Text(party.code ?? '', style: K.headline.copyWith(fontSize: size * 1.5, letterSpacing: size * .15)),
        ]),
      );

  Widget _voteWide(MediaItem f, double w) => Stack(fit: StackFit.expand, children: [
        Backdrop.of(f, dim: true),
        Positioned(
          left: 56,
          top: 60,
          width: w - 56 - 56 - 420 - 70,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Киновечер: фильм ${night.turn + 1} из ${night.deck.length}', style: K.label.copyWith(fontSize: 25, color: orange)),
            const SizedBox(height: 22),
            Text(f.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: K.heroFor(f.title, most: 118)),
            const SizedBox(height: 18),
            StageMeta(f),
            if (f.summary.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(f.summary, maxLines: 3, overflow: TextOverflow.ellipsis, style: K.body.copyWith(fontSize: 23)),
            ],
            const SizedBox(height: 30),
            Text(_say, style: K.headline.copyWith(fontSize: night.voters.length < 2 ? 30 : 44, height: 1.15)),
            const SizedBox(height: 20),
            Wrap(spacing: 16, runSpacing: 12, children: _buttons(28)),
          ]),
        ),
        Positioned(right: 56, top: 60, width: 420, height: 630, child: ClipRRect(borderRadius: BorderRadius.circular(20), child: Cover(f))),
        Positioned(
          left: 56,
          right: 56,
          bottom: 34,
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            for (final id in night.voters.take(7)) Padding(padding: const EdgeInsets.only(right: 20), child: _seat(id, 76)),
            const Spacer(),
            _code(32),
          ]),
        ),
      ]);

  Widget _voteNarrow(MediaItem f) => Column(children: [
        Text('Киновечер: фильм ${night.turn + 1} из ${night.deck.length}', style: K.label.copyWith(color: orange)),
        const SizedBox(height: 12),
        SizedBox(width: 210, height: 315, child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Cover(f))),
        const SizedBox(height: 14),
        Text(f.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: K.heroFor(f.title, most: 42)),
        const SizedBox(height: 8),
        Text([f.year, f.genre].where((s) => s.isNotEmpty).join(', '), textAlign: TextAlign.center, style: K.small),
        const SizedBox(height: 14),
        Text(_say, textAlign: TextAlign.center, style: K.shelf),
        const SizedBox(height: 14),
        Wrap(spacing: 12, runSpacing: 10, alignment: WrapAlignment.center, children: _buttons(18)),
        const SizedBox(height: 22),
        Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [for (final id in night.voters) _seat(id, 52)]),
        const SizedBox(height: 18),
        _code(20),
      ]);

  static const _together = {2: 'оба', 3: 'все трое', 4: 'все четверо', 5: 'все пятеро', 6: 'все шестеро', 7: 'все семеро'};
  String get _how => night.all
      ? 'Совпало: хотят ${_together[night.voters.length] ?? 'все'}'
      : 'Единогласно не вышло, но этот хотят больше всего';

  List<Widget> _after(double size) => [
        StageButton('Гасим свет', _begin, first: true, size: size),
        if (night.host) StageButton('Голосовать дальше', () => night.again(MovieNight.pick()), size: size, quiet: true),
      ];

  Widget _matchWide(MediaItem f, double w) => Stack(fit: StackFit.expand, children: [
        Backdrop.of(f),
        Curtains(key: ValueKey(f.url)),
        Positioned(
          left: w * .17,
          right: w * .17,
          top: 0,
          bottom: 0,
          child: Row(children: [
            SizedBox(width: 340, height: 510, child: ClipRRect(borderRadius: BorderRadius.circular(18), child: Cover(f))),
            const SizedBox(width: 50),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_how, style: K.label.copyWith(fontSize: 27, color: K.amber)),
                const SizedBox(height: 18),
                Text(f.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: K.heroFor(f.title, most: 104)),
                const SizedBox(height: 18),
                StageMeta(f),
                const SizedBox(height: 32),
                Wrap(spacing: 14, runSpacing: 12, children: _after(26)),
              ]),
            ),
          ]),
        ),
      ]);

  Widget _matchNarrow(MediaItem f) => Column(children: [
        Text(_how, textAlign: TextAlign.center, style: K.label.copyWith(color: K.amber)),
        const SizedBox(height: 14),
        SizedBox(width: 240, height: 360, child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Cover(f))),
        const SizedBox(height: 16),
        Text(f.title, textAlign: TextAlign.center, style: K.heroFor(f.title, most: 46)),
        const SizedBox(height: 18),
        Wrap(spacing: 12, runSpacing: 10, alignment: WrapAlignment.center, children: _after(17)),
      ]);
}

/// Two orange curtains that part once and stay at the sides.
class Curtains extends StatelessWidget {
  const Curtains({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .5, end: .14),
          duration: Tizen.light || MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 1400),
          curve: Curves.easeInOutCubic,
          builder: (_, part, _) => CustomPaint(painter: _CurtainPainter(part), size: Size.infinite),
        ),
      );
}

class _CurtainPainter extends CustomPainter {
  const _CurtainPainter(this.part);

  /// How much of the width each curtain covers: gathered, its folds get narrower.
  final double part;
  static const _folds = 7;

  @override
  void paint(Canvas canvas, Size size) {
    for (final right in [false, true]) {
      canvas.save();
      if (right) {
        canvas
          ..translate(size.width, 0)
          ..scale(-1, 1);
      }
      final fold = size.width * part / _folds;
      for (var i = 0; i < _folds; i++) {
        final r = Rect.fromLTWH(i * fold, 0, fold + 1, size.height - (i.isEven ? 0 : 14));
        canvas.drawRRect(
          RRect.fromRectAndCorners(r, bottomLeft: Radius.circular(fold / 2), bottomRight: Radius.circular(fold / 2)),
          Paint()
            ..shader = const LinearGradient(colors: [Color(0xFF8A3506), orange, Color(0xFF6B2803)], stops: [0, .45, 1]).createShader(r),
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_CurtainPainter old) => old.part != part;
}

