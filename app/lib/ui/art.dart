import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../core/imdb.dart';
import '../core/models.dart';
import '../core/pictures.dart';
import '../core/tizen.dart';
import 'sample_art.dart';
import 'theme.dart';
import 'widgets.dart';

/// What the remote is on (Kinolet's card): a little larger, with an amber line standing off it.
class Lit extends StatelessWidget {
  const Lit({super.key, required this.on, required this.child, this.radius = 10});
  final bool on;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedScale(
        scale: on ? 1.045 : 1,
        duration: Tizen.light ? Duration.zero : K.quick,
        curve: K.ease,
        child: Stack(clipBehavior: Clip.none, fit: StackFit.passthrough, children: [
          child,
          if (on)
            Positioned.fill(
              left: -5,
              top: -5,
              right: -5,
              bottom: -5,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius + 4), border: Border.all(color: K.amber, width: 2.5)),
                ),
              ),
            ),
        ]),
      );
}

/// The dark under words set on a picture.
const cardShade = DecoratedBox(
  decoration: BoxDecoration(
    gradient: LinearGradient(begin: Alignment(0, -.1), end: Alignment.bottomCenter, colors: [Color(0x0007080C), Color(0xE607080C)]),
  ),
);

class Progress extends StatelessWidget {
  const Progress(this.part, {super.key});
  final double part;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: Color(0x55F4EFE6)),
            FractionallySizedBox(
                alignment: Alignment.centerLeft, widthFactor: part.clamp(.02, 1), child: const ColoredBox(color: K.amber)),
          ]),
        ),
      );
}

/// A wide card: the still, the title set on it, and how much was watched.
class StillCard extends StatelessWidget {
  const StillCard({super.key, required this.art, this.fallback = '', required this.title, this.note = '', this.part, this.on = false, this.corner, this.sample = false});

  /// A drawn picture until there is a real one.
  final bool sample;
  final String art, fallback, title, note;
  final double? part;
  final bool on;
  final Widget? corner;

  @override
  Widget build(BuildContext context) => Lit(
        on: on,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(fit: StackFit.expand, children: [
            NetImage(art,
                fallback: fallback, loading: sample ? SampleArt(title) : null, missing: sample ? SampleArt(title) : null),
            cardShade,
            Positioned(
              left: 12,
              right: 12,
              bottom: part == null ? 11 : 19,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: K.card.copyWith(fontSize: 21)),
                if (note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: K.small.copyWith(color: K.screen)),
                  ),
              ]),
            ),
            if (part != null) Positioned(left: 12, right: 12, bottom: 9, child: Progress(part!)),
            ?corner,
          ]),
        ),
      );
}

/// A title's picture over a large area: the wide still when one is known. Otherwise only the site's
/// upright cover: whole at the right, and its own colours (the cover at a few pixels) behind.
class TitleArt extends StatelessWidget {
  const TitleArt({super.key, this.wide, required this.poster, this.thumb = '', this.title = ''});

  /// Of the drawn picture, until there is a real one.
  final String title;
  final String? wide;
  final String poster, thumb;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = wide, h = box.maxHeight;
        // 1280 pixels across are enough under the shades, and half the memory of 1080p.
        final sample = title.isEmpty ? null : SampleArt(title);
        if (!NetImage.usable(w) && !NetImage.usable(poster) && !NetImage.usable(thumb)) return sample ?? const SizedBox();
        final under = box.maxWidth < h * 1.1 ? NetImage(poster, fallback: thumb) : _upright(h);
        return NetImage.usable(w) ? NetImage(w!, maxPixels: 1280, missing: under, loading: sample) : under;
      });

  Widget _upright(double h) => Stack(fit: StackFit.expand, children: [
          NetImage(poster, fallback: thumb, maxPixels: 20, quality: FilterQuality.high),
          const ColoredBox(color: Color(0x6607080C)),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: h * 2 / 3,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: const LinearGradient(colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF)], stops: [0, .5]).createShader,
              child: NetImage(poster, fallback: thumb),
            ),
          ),
        ]);
}

/// The whole screen behind a page: the picture of the title in hand. It waits for the remote to rest
/// before it changes, so running along a shelf loads no large pictures.
class Backdrop extends StatefulWidget {
  const Backdrop({super.key, this.wide, required this.poster, this.thumb = '', this.dim = false, this.over, this.title = ''});

  /// The title's wide picture, else IMDb's poster, else the site's small cover.
  factory Backdrop.of(MediaItem? m, {bool dim = false, String? wide, Widget? over}) {
    final url = m?.url ?? '', found = Imdb.shared.wide(url), poster = Imdb.shared.poster(url, width: 1000);
    final large = wide ?? (found.isNotEmpty ? found : Pictures.known(url)?.wide);
    // Nothing known yet: the drawn one, not the site's small cover that would be changed in a moment.
    if (large == null && poster.isEmpty && !Imdb.shared.settled(url)) {
      return Backdrop(poster: '', title: m?.title ?? '', dim: dim, over: over);
    }
    return Backdrop(
      title: m?.title ?? '',
      wide: large,
      poster: poster.isNotEmpty ? poster : m?.poster ?? '',
      thumb: poster.isNotEmpty && NetImage.usable(m?.poster) ? m!.poster : m?.thumb ?? '',
      dim: dim,
      over: over,
    );
  }

  /// Moving pictures over the still one, under the shades.
  final Widget? over;
  final String? wide;
  final String poster, thumb, title;
  final bool dim;

  @override
  State<Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<Backdrop> {
  late var _shown = _now;
  Timer? _wait;

  /// Which picture in turn: back to the one before, still fading out, must not be taken for it.
  int _turn = 0;
  (String?, String, String, String) get _now => (widget.wide, widget.poster, widget.thumb, widget.title);

  @override
  void didUpdateWidget(Backdrop old) {
    super.didUpdateWidget(old);
    _wait?.cancel();
    if (_shown == _now) return;
    if (_shown.$2.isEmpty && _shown.$3.isEmpty && _shown.$4.isEmpty) {
      _shown = _now;
      return;
    }
    _wait = Timer(const Duration(milliseconds: 260), () => setState(() {
          _shown = _now;
          _turn++;
        }));
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: K.ink),
            AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : K.scene,
              layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
              child: TitleArt(key: ValueKey(_turn), wide: _shown.$1, poster: _shown.$2, thumb: _shown.$3, title: _shown.$4),
            ),
            ?widget.over,
            const DecoratedBox(
              decoration: BoxDecoration(
                // Starts from the plain dark: the side rail goes on from it with no seam.
                gradient: LinearGradient(colors: [K.ink, Color(0xB807080C), Color(0x1F07080C), Color(0x0007080C)], stops: [0, .32, .7, 1]),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x6607080C), Color(0x0007080C), Color(0x3307080C), K.ink],
                    stops: [0, .22, .5, 1]),
              ),
            ),
            AnimatedOpacity(opacity: widget.dim ? .4 : 0, duration: K.move, child: const ColoredBox(color: K.ink)),
          ]),
        ),
      );
}

/// Rating, then the facts in one line, and the small marks after them.
class MetaLine extends StatelessWidget {
  const MetaLine({super.key, this.kp = '', this.imdb = '', required this.words, this.marks = const []});
  final String kp, imdb;
  final List<String> words;
  final List<Widget> marks;

  static Widget mark(String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(border: Border.all(color: const Color(0x66F4EFE6)), borderRadius: BorderRadius.circular(4)),
        child: Text(s, style: K.small.copyWith(color: K.screen, fontSize: 12)),
      );

  @override
  Widget build(BuildContext context) {
    final said = words.where((w) => w.isNotEmpty).join('  ·  ');
    return Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if ((double.tryParse(imdb) ?? 0) > 0)
        Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(CupertinoIcons.star_fill, size: 13, color: K.amber),
          const SizedBox(width: 4),
          Text('IMDb $imdb', style: K.label.copyWith(color: K.gold)),
        ]),
      if ((double.tryParse(kp) ?? 0) > 0) Text('КП $kp', style: K.label.copyWith(color: K.muted)),
      if (said.isNotEmpty)
        Text(said, maxLines: 2, overflow: TextOverflow.ellipsis, style: K.label.copyWith(color: const Color(0xFFD5D3CF))),
      ...marks,
    ]);
  }
}

/// A button under the remote that holds no focus of its own (the page says whether it is [on]):
/// quiet glass, or a solid light.
class GlassButton extends StatelessWidget {
  const GlassButton(this.label, {super.key, this.icon, this.on = false, this.onTap});
  final String label;
  final IconData? icon;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = on ? K.ink : K.screen;
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: K.quick,
          curve: K.ease,
          padding: EdgeInsets.fromLTRB(icon == null ? 20 : 15, 11, 20, 11),
          decoration: BoxDecoration(color: on ? K.amber : K.glass, borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 20, color: ink), const SizedBox(width: 8)],
            Text(label, style: K.label.copyWith(color: ink, fontWeight: FontWeight.w800)),
          ]),
        ),
      ),
    );
  }
}

/// Which of several is shown.
class Dots extends StatelessWidget {
  const Dots({super.key, required this.count, required this.at});
  final int count, at;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: K.move,
            margin: const EdgeInsets.only(right: 6),
            width: i == at ? 22 : 6,
            height: 6,
            decoration: BoxDecoration(color: i == at ? K.amber : const Color(0x66F4EFE6), borderRadius: BorderRadius.circular(3)),
          ),
      ]);
}
