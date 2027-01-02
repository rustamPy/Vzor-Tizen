import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show GestureBinding, PointerDownEvent;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';

import '../core/diag.dart';
import '../core/imdb.dart';
import '../core/models.dart';
import '../core/posters.dart';
import '../core/premium.dart';
import '../core/settings.dart';
import '../core/site.dart';
import 'art.dart';
import 'detail.dart';
import 'player_look.dart' show PlayerLook;
import 'sample_art.dart';
import 'theme.dart';
import '../core/tizen.dart';

/// The app's colours by their place; the palette itself is [K].
class AppColors {
  static const bg = K.ink;
  static const card = K.night;
  static const cardHi = K.slate;
  static const accent = K.amber;
  static const secondary = K.muted;
}

/// Room for the side rail, and for Kinolet's wide pages: computers, tablets, and every TV (the
/// remote reaches the rail with Left from anywhere).
bool wideLayout(BuildContext context) => Orientation2.tv || MediaQuery.sizeOf(context).width >= 800;

/// A cover from the site: the sharp version once it is known (switched to without a
/// blank in between), [fallback] when [url] is missing or fails. No link getting through (the VPN
/// or the internet gone for a moment) is tried again by itself: the box stayed grey until the
/// screen was opened anew (25.12).
class NetImage extends StatefulWidget {
  const NetImage(this.url,
      {super.key, this.fallback = '', this.sharp = '', this.fit = BoxFit.cover, this.maxPixels, this.quality = FilterQuality.medium, this.missing, this.loading});
  final String url;
  final String fallback;

  /// A sharper picture from elsewhere, tried first. [url] takes its place when it fails or is slow.
  final String sharp;
  final BoxFit fit;

  /// Shown when there is no such picture, in place of the grey box.
  final Widget? missing;

  /// Shown until the picture is in, in place of the grey box.
  final Widget? loading;

  /// Decoded no larger than this, whatever it is shown at.
  final int? maxPixels;
  final FilterQuality quality;

  /// Only real links: players put a 1×1 "data:" placeholder where a picture is lazy-loaded.
  static bool usable(String? u) => u != null && (u.startsWith('https://') || u.startsWith('http://'));

  /// The wait before another try after [tries] failed ones, null for no more: a server's own
  /// "no such picture" is final, a broken connection is not.
  static Duration? again(Object error, int tries) {
    if (error is NetworkImageLoadException && error.statusCode < 500) return null;
    if (error is! IOException && error is! NetworkImageLoadException && error is! TimeoutException) return null;
    const waits = [3, 6, 12, 25, 45];
    return tries < 20 ? Duration(seconds: waits[min(tries, waits.length - 1)]) : null;
  }

  @override
  State<NetImage> createState() => _NetImageState();
}

class _NetImageState extends State<NetImage> {
  String get url => widget.url;
  String get fallback => widget.fallback;
  BoxFit get fit => widget.fit;

  Timer? _timer;
  int _tries = 0;

  /// Runs until the sharp picture is in; after it the site's own is shown.
  Timer? _patience;
  bool _late = false;

  /// The sharp link that came in, or failed and was replaced.
  String _settled = '';

  void _stopWaiting() {
    _patience?.cancel();
    _patience = null;
  }

  @override
  void didUpdateWidget(NetImage old) {
    super.didUpdateWidget(old);
    if (old.sharp != widget.sharp) {
      _stopWaiting();
      _late = false;
    }
    if (old.url == url && old.fallback == fallback) return;
    _timer?.cancel();
    _timer = null;
    _tries = 0;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _stopWaiting();
    super.dispose();
  }

  /// Every link failed, the last with [error].
  void _failed(Object error) {
    if (_timer != null) return;
    final wait = NetImage.again(error, _tries);
    if (wait == null) return;
    _timer = Timer(wait, () {
      _timer = null;
      if (mounted) setState(() => _tries++);
    });
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = widget.loading ?? const ColoredBox(color: AppColors.card);
    final own = NetImage.usable(url) ? url : (NetImage.usable(fallback) ? fallback : '');
    final sharp = !_late && NetImage.usable(widget.sharp) ? widget.sharp : '';
    final first = own.isEmpty ? sharp : own;
    if (first.isEmpty) return widget.missing ?? placeholder;
    if (sharp.isNotEmpty && own.isNotEmpty && _settled != sharp) {
      _patience ??= Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _late = true);
      });
    }
    // Decoded at the size it is shown (a poster cell, not the whole picture): scrolling the rows
    // stuttered on TV boxes and older phones decoding full pictures.
    return LayoutBuilder(builder: (context, box) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final side = [box.maxWidth, box.maxHeight].where((v) => v.isFinite && v > 0).fold<double>(0, max);
      // A weak TV: covers and backgrounds a little softer, in half the memory.
      final shown = side > 0 ? (side * dpr).round() : null;
      // The site's covers are 330 high; a sharp one is worth a few more.
      final light = side >= 400 ? 960 : sharp.isEmpty ? 330 : 420;
      final most = !Tizen.light ? widget.maxPixels : min(widget.maxPixels ?? light, light);
      final px = shown == null || most == null ? shown ?? most : min(shown, most);
      ImageProvider provider(String link) {
        // The site's cookies are for the site alone.
        final headers = SiteClient.shared.imageHeaders;
        if (!link.startsWith('${SiteClient.base}/')) headers.remove('Cookie');
        if (link == sharp) headers.remove('Referer');
        final net = NetworkImage(link, headers: headers);
        return px == null ? net : ResizeImage(net, width: px, height: px, policy: ResizeImagePolicy.fit, allowUpscaling: false);
      }

      return ValueListenableBuilder<int>(
      valueListenable: Posters.changed,
      builder: (context, _, _) {
        final u = sharp.isEmpty ? Posters.best(first) : sharp;
        Widget image(String link, Widget Function(Object) onError) => Image(
              key: ValueKey(_tries),
              image: provider(link),
              fit: fit,
              width: double.infinity,
              height: double.infinity,
              gaplessPlayback: true,
              filterQuality: Tizen.light ? FilterQuality.low : widget.quality,
              // Until the first picture is in, the grey box shows under it; when the link changes,
              // the old picture stays (gapless) instead of a blank.
              frameBuilder: (context, child, frame, sync) {
                if (frame == null && !sync) return Stack(fit: StackFit.expand, children: [placeholder, child]);
                _settled = sharp;
                _stopWaiting();
                return child;
              },
              errorBuilder: (_, e, _) => onError(e),
            );
        // Then the link as saved, then the fallback (in today's cover folder, then as saved).
        final tries = <String>[Posters.best(first), first];
        if (NetImage.usable(fallback)) tries.addAll([Posters.current(fallback), fallback]);
        Widget next(int i, Object error) {
          while (i < tries.length && (tries[i] == u || tries.indexOf(tries[i]) < i)) {
            i++;
          }
          if (i < tries.length) return image(tries[i], (e) => next(i + 1, NetImage.again(error, 0) != null ? error : e));
          _failed(error);
          return widget.missing ?? placeholder;
        }

        return image(u, (e) => next(0, e));
      },
    );
    });
  }
}

/// [play], [over]: see [DetailScreen].
void openMedia(BuildContext context, MediaItem m, {String? play, bool over = false}) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => DetailScreen(item: m, play: play, over: over)));
}

class RatingBadge extends StatelessWidget {
  const RatingBadge(this.item, {super.key});
  final MediaItem item;

  @override
  Widget build(BuildContext context) => WithImdb(item, _box);

  Widget _box(String rating) {
    final r = double.tryParse(rating) ?? 0;
    if (r <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(5, 2, 6, 2),
      decoration: BoxDecoration(color: const Color(0xCC07080C), borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(CupertinoIcons.star_fill, size: 10, color: K.amber),
        const SizedBox(width: 3),
        Text(r.toStringAsFixed(1), style: K.small.copyWith(fontSize: 12, color: K.gold)),
      ]),
    );
  }
}

/// Draws with the IMDb rating of [item], empty until it is known, and has it looked up
/// while on screen.
class WithImdb extends StatefulWidget {
  const WithImdb(this.item, this.builder, {super.key});
  final MediaItem item;
  final Widget Function(String rating) builder;

  @override
  State<WithImdb> createState() => _WithImdbState();
}

class _WithImdbState extends State<WithImdb> {
  @override
  void initState() {
    super.initState();
    Imdb.shared.want(widget.item);
  }

  @override
  void didUpdateWidget(WithImdb old) {
    super.didUpdateWidget(old);
    if (old.item.url == widget.item.url) return;
    Imdb.shared.leave(old.item);
    Imdb.shared.want(widget.item);
  }

  @override
  void dispose() {
    Imdb.shared.leave(widget.item);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: Imdb.shared, builder: (_, _) => widget.builder(Imdb.shared.of(widget.item.url)));
}

/// A title's cover: a drawn one, then IMDb's poster. The site's own, small and not sharp, only when IMDb has
/// none or does not answer: one picture turning into another along a whole shelf was no pleasure to look at.
class Cover extends StatefulWidget {
  const Cover(this.item, {super.key, this.width});
  final MediaItem item;

  /// How wide IMDb's is asked for.
  final int? width;
  static const patience = Duration(seconds: 10);

  @override
  State<Cover> createState() => _CoverState();
}

class _CoverState extends State<Cover> {
  Timer? _patience;
  bool _late = false;

  @override
  void initState() {
    super.initState();
    _wait();
  }

  void _wait() {
    _late = false;
    _patience?.cancel();
    if (!Imdb.shared.settled(widget.item.url)) _patience = Timer(Cover.patience, () => setState(() => _late = true));
  }

  @override
  void didUpdateWidget(Cover old) {
    super.didUpdateWidget(old);
    if (old.item.url != widget.item.url) _wait();
  }

  @override
  void dispose() {
    _patience?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WithImdb(widget.item, (_) {
        final m = widget.item, sharp = Imdb.shared.poster(m.url, width: widget.width ?? (Tizen.light ? 320 : 500));
        final sample = SampleArt(m.title);
        if (sharp.isEmpty && !_late && !Imdb.shared.settled(m.url)) return sample;
        return NetImage(m.poster, fallback: m.thumb, sharp: sharp, loading: sample, missing: sample);
      });
}

/// Focus frames only after the arrows or Tab were pressed, gone at the next tap or click. Flutter
/// counts a Mac's mouse as "keyboard" use: every click left an orange frame and an orange shade
/// on what was clicked (15.12).
class KeyNav {
  static bool _started = false;
  static final _keys = {
    LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.tab,
  };

  static void init() {
    if (_started) return;
    _started = true;
    _set(false);
    HardwareKeyboard.instance.addHandler((e) {
      if (e is KeyDownEvent && _keys.contains(e.logicalKey)) _set(true);
      return false;
    });
    GestureBinding.instance.pointerRouter.addGlobalRoute((e) {
      if (e is PointerDownEvent) _set(false);
    });
  }

  static void _set(bool keys) {
    final want = keys ? FocusHighlightStrategy.alwaysTraditional : FocusHighlightStrategy.alwaysTouch;
    if (FocusManager.instance.highlightStrategy != want) FocusManager.instance.highlightStrategy = want;
  }
}

/// Something to open with a tap or with a TV remote: the arrows land on it, OK opens it, the menu
/// key does the long press. [builder] gets whether it is the one picked with the remote, to frame
/// it; with touch nothing looks different (no frame, no ripple, as the plain tap area before).
class TapCard extends StatefulWidget {
  const TapCard({super.key, required this.onTap, this.onLongPress, required this.builder, this.first = false});

  /// The remote begins here.
  final bool first;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget Function(BuildContext context, bool focused) builder;

  @override
  State<TapCard> createState() => _TapCardState();
}

class _TapCardState extends State<TapCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final remote = _focused && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) {
        if (widget.onLongPress == null || e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.contextMenu)
          return KeyEventResult.ignored;
        widget.onLongPress!();
        return KeyEventResult.handled;
      },
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        autofocus: widget.first,
        onFocusChange: (f) => setState(() => _focused = f),
        focusColor: Colors.transparent,
        hoverColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        child: widget.builder(context, remote),
      ),
    );
  }
}

/// The frame around what the remote is on.
BoxDecoration focusFrame(double radius) => BoxDecoration(
  borderRadius: BorderRadius.circular(radius),
  border: Border.all(color: K.amber, width: 2.5),
);

/// Poster with rating badge, title and a second line, like the iOS app.
/// "2 раза", "5 раз".
String times(int n) => '$n ${n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14) ? 'раза' : 'раз'}';

/// Whole viewings in words: the first one, then how many times it was watched again.
String viewingsText(int n) => n <= 1 ? 'Просмотрено полностью' : 'Просмотрено полностью ${times(n)}, пересмотрено ${times(n - 1)}';

/// "×2" on the corner of a poster watched whole more than once; the mouse over it says it in words.
class ViewingsBadge extends StatelessWidget {
  const ViewingsBadge(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) => count < 2
      ? const SizedBox.shrink()
      : Tooltip(
          message: viewingsText(count),
          // Only the mouse: a long press on the poster stays its own menu.
          triggerMode: TooltipTriggerMode.manual,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(5)),
            child: Text('×$count', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
          ),
        );
}

/// Ten stars to mark a title; the mark given pressed again takes it back.
class StarRating extends StatelessWidget {
  const StarRating({super.key, required this.value, required this.onRate, this.color = AppColors.secondary});
  final int value;
  final void Function(int) onRate;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        FittedBox(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 1; i <= 10; i++)
              Semantics(
                label: 'Оценка $i из 10',
                button: true,
                child: InkResponse(
                  radius: 20,
                  onTap: () => onRate(i == value ? 0 : i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 7),
                    child: Icon(i <= value ? CupertinoIcons.star_fill : CupertinoIcons.star,
                        size: 25, color: i <= value ? Colors.amber : Colors.white38),
                  ),
                ),
              ),
          ]),
        ),
        Text(value > 0 ? 'Моя оценка: $value из 10' : 'Поставь свою оценку', style: TextStyle(color: color, fontSize: 13)),
      ]);
}

class PosterCard extends StatelessWidget {
  const PosterCard(this.item, {super.key, this.subtitle, this.progress, this.badge, this.viewings = 0, this.onLongPress, this.first = false});
  final bool first;
  final MediaItem item;
  final int viewings;
  final VoidCallback? onLongPress;
  final String? subtitle;
  final double? progress;
  final Widget? badge;

  @override
  Widget build(BuildContext context) => TapCard(
        first: first,
        onTap: () => openMedia(context, item),
        onLongPress: onLongPress,
        builder: (context, focused) => AspectRatio(
          aspectRatio: 2 / 3,
          child: PosterFace(item, on: focused, subtitle: subtitle, progress: progress, badge: badge, viewings: viewings),
        ),
      );
}

/// A cover with its title set on it, as on Kinolet's cards (upright here: the site has only such).
class PosterFace extends StatelessWidget {
  const PosterFace(this.item, {super.key, this.on = false, this.subtitle, this.progress, this.badge, this.viewings = 0});
  final MediaItem item;
  final bool on;
  final int viewings;
  final String? subtitle;
  final double? progress;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final sub = subtitle ?? (item.info.isNotEmpty ? item.info : item.year);
    return Lit(
      on: on,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(fit: StackFit.expand, children: [
          Cover(item),
          cardShade,
          Positioned(
            left: 7,
            top: 7,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
              if (Premium.isRezka(item.url)) PremiumStar(item.url),
              RatingBadge(item),
            ]),
          ),
          Positioned(
            right: 7,
            top: 7,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, spacing: 6, children: [?badge, ViewingsBadge(viewings)]),
          ),
          Positioned(
            left: 10,
            right: 10,
            bottom: progress == null ? 10 : 18,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(item.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: K.card.copyWith(fontSize: 18)),
              if (sub.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: K.small.copyWith(fontSize: 12)),
                ),
            ]),
          ),
          if (progress != null) Positioned(left: 10, right: 10, bottom: 8, child: Progress(progress!)),
        ]),
      ),
    );
  }
}

/// The star on a title that needs HDRezka's subscription.
class PremiumStar extends StatefulWidget {
  const PremiumStar(this.url, {super.key});
  final String url;

  @override
  State<PremiumStar> createState() => _PremiumStarState();
}

class _PremiumStarState extends State<PremiumStar> {
  @override
  void initState() {
    super.initState();
    Premium.shared.ask(widget.url);
  }

  @override
  void didUpdateWidget(PremiumStar old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) Premium.shared.ask(widget.url);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Premium.shared,
        builder: (_, _) => Premium.shared.paid(widget.url) != true
            ? const SizedBox.shrink()
            : Semantics(
                label: 'Нужна подписка Premium',
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(color: K.amber, shape: BoxShape.circle),
                  child: const Icon(CupertinoIcons.star_fill, size: 17, color: K.ink),
                ),
              ),
      );
}

/// Hides HDRezka's paid titles from the lists and the search, or shows them again.
class PremiumChip extends StatelessWidget {
  const PremiumChip({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Premium.shared,
        builder: (_, _) => FilterChip(
          avatar: const Icon(CupertinoIcons.star_fill, size: 14, color: K.amber),
          label: const Text('Скрыть Premium'),
          selected: Premium.shared.hide,
          showCheckmark: false,
          onSelected: Premium.shared.setHide,
        ),
      );
}

/// The same button in the menu at the left.
({Widget icon, String label}) premiumItem() {
  final hidden = Premium.shared.hide;
  return (
    icon: Icon(hidden ? CupertinoIcons.star_slash : CupertinoIcons.star_fill),
    label: !Orientation2.tv ? 'Premium' : hidden ? 'Вернуть Premium' : 'Скрыть Premium',
  );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.onAll});
  final String title;
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Expanded(child: Text(title, style: K.shelf.copyWith(fontSize: 20))),
          if (onAll != null)
            TapCard(
              onTap: onAll!,
              builder: (_, focused) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: focused ? K.amber : null, borderRadius: BorderRadius.circular(8)),
                child: Text('Все', style: K.label.copyWith(color: focused ? K.ink : K.amber)),
              ),
            ),
        ]),
      );
}

class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.width, required this.height, this.radius = 10});
  final double width, height, radius;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    if (!Tizen.light) c.repeat(reverse: true); // a whole page of them kept a weak TV busy
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (_, _) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(AppColors.card, AppColors.cardHi, c.value),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        ),
      );
}

/// Horizontal shelf of posters.
class PosterRow extends StatelessWidget {
  const PosterRow({super.key, required this.items, this.loading = false, this.width, this.onHold});

  /// A card held.
  final void Function(MediaItem m)? onHold;
  final List<MediaItem> items;
  final bool loading;
  final double? width;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Premium.shared,
        builder: (context, _) => _row(context, Premium.shared.shown(items), loading || Premium.shared.waiting(items)),
      );

  Widget _row(BuildContext context, List<MediaItem> items, bool loading) {
    final width = this.width ?? (wideLayout(context) ? 150 : 118), h = width * 1.5;
    if (items.isEmpty && loading) {
      return SizedBox(
        height: h,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 6,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (_, _) => Align(alignment: Alignment.topCenter, child: Shimmer(width: width, height: width * 1.5)),
        ),
      );
    }
    return SizedBox(
      height: h,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none, // the frame of the card in hand stands off it
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (c, i) => SizedBox(width: width, child: PosterCard(items[i], onLongPress: onHold == null ? null : () => onHold!(items[i]))),
      ),
    );
  }
}

SliverGridDelegate posterGrid() => const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 168,
      mainAxisSpacing: 16,
      crossAxisSpacing: 14,
      childAspectRatio: 2 / 3,
    );

class ErrorView extends StatelessWidget {
  const ErrorView(this.error, {super.key, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(CupertinoIcons.wifi_slash, size: 42, color: AppColors.secondary),
            const SizedBox(height: 14),
            Text('$error', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.secondary)),
            const SizedBox(height: 14),
            FilledButton(onPressed: onRetry, child: const Text('Повторить')),
          ]),
        ),
      );
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.icon, required this.title, this.text});
  final IconData icon;
  final String title;
  final String? text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 52, color: AppColors.secondary),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: K.headline.copyWith(fontSize: 28)),
            if (text != null) ...[
              const SizedBox(height: 8),
              Text(text!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.secondary, fontSize: 14)),
            ],
          ]),
        ),
      );
}

/// A paged grid of cards: categories and search share it.
class PagedGrid extends StatefulWidget {
  const PagedGrid({super.key, required this.load, this.header});
  final Future<PageData> Function(int page) load;
  final Widget? header;

  @override
  State<PagedGrid> createState() => _PagedGridState();
}

class _PagedGridState extends State<PagedGrid> {
  final items = <MediaItem>[];
  final _scroll = ScrollController();
  int page = 0;
  bool more = true;
  bool loading = false;
  Object? error;

  @override
  void initState() {
    super.initState();
    _next();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Reads on while little more than half a screen is left below. Asked after each build too: on a
  /// wide screen the site's ten titles leave nothing to scroll, so scrolling alone never asked.
  void _fill() {
    if (!mounted || loading || !more || error != null) return;
    if (_scroll.hasClients) {
      final p = _scroll.position;
      if (!p.hasContentDimensions || p.extentAfter > max(500, p.viewportDimension * .6)) return;
    }
    _next();
  }

  Future<void> _next() async {
    if (loading || !more) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final p = await widget.load(page + 1);
      final seen = items.map((e) => e.url).toSet();
      items.addAll(p.cards.where((c) => !seen.contains(c.url)));
      page++;
      more = p.next && p.cards.isNotEmpty;
    } catch (e) {
      error = e;
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Premium.shared,
        builder: (context, _) {
          final shown = Premium.shared.shown(items), waiting = Premium.shared.waiting(items);
          if (!waiting && !loading && more && error == null) WidgetsBinding.instance.addPostFrameCallback((_) => _fill());
          return _grid(context, shown, loading || waiting);
        },
      );

  Widget _grid(BuildContext context, List<MediaItem> items, bool loading) {
    if (items.isEmpty && error != null) return ErrorView(error!, onRetry: _next);
    if (items.isEmpty && !loading) return const EmptyView(icon: CupertinoIcons.search, title: 'Ничего не найдено');
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (error == null) _fill();
        return false;
      },
      child: CustomScrollView(controller: _scroll, slivers: [
        if (widget.header != null) SliverToBoxAdapter(child: widget.header),
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: items.isEmpty
              ? SliverGrid(
                  gridDelegate: posterGrid(),
                  delegate: SliverChildBuilderDelegate((c, i) => const Shimmer(width: 168, height: 252), childCount: 12),
                )
              : SliverGrid(
                  gridDelegate: posterGrid(),
                  delegate: SliverChildBuilderDelegate((c, i) => PosterCard(items[i]), childCount: items.length),
                ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 32),
            child: Center(
              child: loading && items.isNotEmpty
                  ? const CircularProgressIndicator()
                  : error != null
                      ? TextButton(onPressed: _next, child: const Text('Не загрузилось. Ещё раз'))
                      : const SizedBox.shrink(),
            ),
          ),
        ),
      ]),
    );
  }
}

String formatBytes(int b) {
  if (b < 1024) return '$b Б';
  const units = ['КБ', 'МБ', 'ГБ', 'ТБ'];
  var v = b / 1024;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 100 || i == 0 ? 0 : 1)} ${units[i]}';
}

String formatMinutes(double s) {
  final m = (s / 60).floor();
  return m >= 60 ? '${m ~/ 60} ч ${m % 60} мин' : '$m мин';
}


/// Phones keep the app upright; the player may turn. Tablets, computers and TVs turn freely.
class Orientation2 {
  /// An Android TV or set-top box: a 1080p TV is only 540 logical pixels tall, so the size alone
  /// would take it for a phone and lock it upright (a narrow strip in the middle of the screen).
  static bool tv = false;

  static bool get phone {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (tv || views.isEmpty || !(Platform.isIOS || Platform.isAndroid)) return false;
    final v = views.first;
    return v.physicalSize.shortestSide / v.devicePixelRatio < 600;
  }

  /// Asks Android whether this is a TV; a screen wider than tall at launch counts as one too
  /// (phones start upright). Some set-top boxes claim a touchscreen and no TV mode, and were
  /// locked upright on the TV (18.12).
  static Future<void> detect() async {
    if (Tizen.on) {
      tv = true;
      return;
    }
    if (!Platform.isAndroid) return;
    var native = false;
    try {
      native = await const MethodChannel('kinolet/app').invokeMethod<bool>('isTv') ?? false;
    } catch (_) {
      // An older app without that answer: the screen's shape alone.
    }
    final views = WidgetsBinding.instance.platformDispatcher.views;
    final size = views.isEmpty ? Size.zero : views.first.physicalSize;
    tv = native || size.width > size.height;
    Diag.log('app', 'tv', {'native': native, 'w': size.width, 'h': size.height, 'tv': tv});
  }

  static void app() {
    // Android's clock and battery lay over the page on a TV box.
    if (tv && Platform.isAndroid) SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (phone) SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }

  /// null: follows the phone; true or false: locks landscape or portrait (the rotate button).
  static void player({bool? landscape}) {
    if (!phone) return;
    SystemChrome.setPreferredOrientations(switch (landscape) {
      true => [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
      false => [DeviceOrientation.portraitUp],
      null => [DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    });
  }
}

/// A section of the site (films, anime, a genre…) with its order picked in the corner.
class SectionScreen extends StatefulWidget {
  const SectionScreen({super.key, required this.title, required this.path});
  final String title;
  final String path;

  @override
  State<SectionScreen> createState() => _SectionScreenState();
}

class _SectionScreenState extends State<SectionScreen> {
  SiteSort sort = Settings.shared.sectionSort;
  late SectionPages pages = SectionPages(widget.path, sort);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (Premium.here) const Padding(padding: EdgeInsets.only(right: 12), child: PremiumChip()),
          if (SiteClient.canSort)
            PopupMenuButton<SiteSort>(
              tooltip: 'Сортировка',
              initialValue: sort,
              onSelected: (v) => setState(() {
                sort = v;
                pages = SectionPages(widget.path, v);
                Settings.shared.setSectionSort(v);
              }),
              itemBuilder: (_) => [
                for (final v in SiteSort.values) CheckedPopupMenuItem(value: v, checked: v == sort, child: Text(v.title)),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(CupertinoIcons.sort_down, size: 20),
                  const SizedBox(width: 4),
                  Text(sort.title, style: const TextStyle(fontSize: 13)),
                ]),
              ),
            ),
        ],
      ),
      body: PagedGrid(key: ValueKey(sort), load: pages.load),
    );
  }
}

/// Inside it the remote's place is shown by the widgets themselves, not by [FocusRing]'s frame
/// (the side rail: a white frame around its tall items looked out of place, 20.12).
class NoFocusRing extends StatelessWidget {
  const NoFocusRing({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A frame around whatever a TV remote or a keyboard is on, over the whole app: the usual focus
/// shade of buttons and rows is all but invisible on the dark screens. Shown only after keys were
/// used (touch and mouse show nothing); cards frame themselves (TapCard), the player takes no frame.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key});

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  Rect? _rect;
  double _radius = 8;
  bool _player = false;
  bool _alive = true;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_measure);
    FocusManager.instance.addListener(_makeRoom);
    FocusManager.instance.addHighlightModeListener(_mode);
    // Measured again after every frame drawn anyway (the focused row moves as its list scrolls),
    // without asking for frames of its own.
    WidgetsBinding.instance.addPersistentFrameCallback((_) {
      if (!_alive || (_rect == null && FocusManager.instance.highlightMode != FocusHighlightMode.traditional)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    });
  }

  @override
  void dispose() {
    _alive = false;
    FocusManager.instance.removeListener(_measure);
    FocusManager.instance.removeListener(_makeRoom);
    FocusManager.instance.removeHighlightModeListener(_mode);
    super.dispose();
  }

  /// On a TV a filled button lights up whole under the remote (K.theme): no frame around that.
  static bool _lights(BuildContext c) {
    if (!Orientation2.tv || PlayerLook.around(c)) return false;
    var button = false;
    c.visitAncestorElements((e) {
      button = e.widget is FilledButton;
      return !button && e.widget is! Scaffold;
    });
    return button;
  }

  void _mode(FocusHighlightMode _) => _measure();

  /// Flutter brings the one in hand just to the edge of the screen, where its frame is cut off: on a
  /// TV some room is left around it. Going back to what the page starts with shows its very start.
  void _makeRoom() {
    final n = FocusManager.instance.primaryFocus, c = n?.context;
    if (!Orientation2.tv || c == null || !c.mounted || n is FocusScopeNode || PlayerLook.around(c)) return;
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) return;
    final box = c.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final done = <Axis>{};
    RenderAbstractViewport? view; // one for every scrollable, from the inside out
    for (var s = Scrollable.maybeOf(c); s != null; s = Scrollable.maybeOf(s.context)) {
      final p = s.position;
      view = RenderAbstractViewport.maybeOf(view == null ? box : view.parent);
      // One that is already moving by itself (the player's bar) is left alone.
      if (view == null) return;
      if (!done.add(p.axis) || !p.hasContentDimensions || p.isScrollingNotifier.value) continue;
      final room = (Offset.zero & box.size).inflate(28);
      final least = view.getOffsetToReveal(box, 1, rect: room, axis: p.axis).offset;
      final most = view.getOffsetToReveal(box, 0, rect: room, axis: p.axis).offset;
      if (least > most) continue; // larger than the screen
      final to = p.axis == Axis.vertical && least <= 0
          ? 0.0
          : p.pixels < least
              ? least
              : p.pixels > most
                  ? most
                  : p.pixels;
      final at = to.clamp(p.minScrollExtent, p.maxScrollExtent);
      if ((at - p.pixels).abs() > .5) p.jumpTo(at);
    }
  }

  void _measure() {
    if (!_alive || !mounted) return;
    Rect? r;
    final n = FocusManager.instance.primaryFocus;
    final c = n?.context;
    if (FocusManager.instance.highlightMode == FocusHighlightMode.traditional && c != null && c.mounted && n is! FocusScopeNode) {
      final screen = MediaQuery.sizeOf(context);
      final box = c.findRenderObject();
      final framedItself = c.findAncestorStateOfType<_TapCardState>() != null || c.findAncestorWidgetOfExactType<NoFocusRing>() != null || _lights(c);
      // Only on the screen in front: a control of the page under it (the "Моё" list under a film's
      // page) kept the focus and its frame hung over the new page (20.12).
      final behind = ModalRoute.of(c)?.isCurrent == false;
      if (!framedItself && !behind && box is RenderBox && box.attached && box.hasSize) {
        // As it is seen: a page laid out on a stage is drawn smaller or larger than it measures.
        final rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
        // Something the size of the screen (the player, a page): no frame.
        if (rect.width * rect.height < screen.width * screen.height * .6 && rect.width > 4 && rect.height > 4) r = rect;
      }
    }
    if (r != _rect && mounted) {
      setState(() {
        _rect = r;
        _player = r != null && PlayerLook.around(c!);
        _radius = r == null ? 8 : min(12, r.shortestSide / 2);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _rect;
    if (r == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: Stack(children: [
        Positioned.fromRect(
          rect: r.inflate(3),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_radius),
              border: Border.all(color: _player ? Colors.white : K.amber, width: 2.5),
              boxShadow: _player ? const [BoxShadow(color: Color(0x66FF7A1A), blurRadius: 10)] : null,
            ),
          ),
        ),
      ]),
    );
  }
}
