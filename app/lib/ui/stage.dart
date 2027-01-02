import 'package:flutter/material.dart';

import '../core/models.dart';
import 'art.dart';
import 'theme.dart';
import 'widgets.dart';

/// The orange of the big numbers, as the hands that deal the cards.
const orange = Color(0xFFFF7A1A);

/// A page laid out 900 high and scaled as a whole to a wide screen ([wide] gets the width it has there), or
/// one that goes down a phone.
class Stage extends StatelessWidget {
  const Stage({super.key, required this.wide, required this.narrow, this.back = true});
  final Widget Function(BuildContext context, double width) wide;
  final Widget Function(BuildContext context) narrow;
  final bool back;
  static const height = 900.0, _least = 1300.0;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight, lying = w >= 720 && w > h;
          Widget page;
          if (lying) {
            final scale = h / height < w / _least ? h / height : w / _least;
            final size = Size(w / scale, h / scale), q = MediaQuery.of(context);
            page = FittedBox(
              child: SizedBox.fromSize(
                size: size,
                child: MediaQuery(
                  data: q.copyWith(size: size, devicePixelRatio: q.devicePixelRatio * scale, textScaler: TextScaler.noScaling),
                  child: Builder(builder: (context) => wide(context, size.width)),
                ),
              ),
            );
          } else {
            page = SafeArea(
              child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 56, 16, 28), child: narrow(context)),
            );
          }
          return Stack(children: [
            Positioned.fill(child: page),
            if (back && !Orientation2.tv)
              const Positioned(left: 0, top: 0, child: SafeArea(child: Padding(padding: EdgeInsets.all(8), child: BackButton()))),
          ]);
        }),
      );
}

/// A title's line of facts, as large as the stage's other words.
class StageMeta extends StatelessWidget {
  const StageMeta(this.item, {super.key});
  final MediaItem item;

  @override
  Widget build(BuildContext context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: WithImdb(item, (r) => MetaLine(imdb: r, words: [item.year, item.info, item.genre])),
      );
}

/// The same cards as everywhere, as large as the stage wants them.
class StagePoster extends StatelessWidget {
  const StagePoster(this.item, {super.key, required this.width, this.first = false, this.subtitle});
  final MediaItem item;
  final double width;
  final bool first;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final q = MediaQuery.of(context), k = width / 150;
    return SizedBox(
      width: width,
      height: width * 1.5,
      child: FittedBox(
        child: SizedBox(
          width: 150,
          height: 225,
          child: MediaQuery(data: q.copyWith(devicePixelRatio: q.devicePixelRatio * k), child: PosterCard(item, first: first, subtitle: subtitle)),
        ),
      ),
    );
  }
}

/// A button of the stage.
class StageButton extends StatelessWidget {
  const StageButton(this.text, this.onPressed, {super.key, this.first = false, this.size = 25, this.node, this.quiet = false});

  /// Not the main one: pale where every button is lit (touch and mouse).
  final bool quiet;
  final String text;
  final VoidCallback? onPressed;
  final bool first;
  final double size;
  final FocusNode? node;

  @override
  Widget build(BuildContext context) => FilledButton(
        focusNode: node,
        autofocus: first,
        onPressed: onPressed,
        style: ButtonStyle(
          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: size * 1.25, vertical: size * .7)),
          textStyle: WidgetStatePropertyAll(K.label.copyWith(fontSize: size, fontWeight: FontWeight.w800)),
          backgroundColor: !quiet
              ? null
              : WidgetStateProperty.resolveWith((s) => Orientation2.tv && s.contains(WidgetState.focused) ? K.amber : K.glass),
          foregroundColor: !quiet
              ? null
              : WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
                  ? K.faint
                  : Orientation2.tv && s.contains(WidgetState.focused)
                      ? K.ink
                      : K.screen),
        ),
        child: Text(text),
      );
}

const monthsOf = [
  'января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря', //
];
const weekdays = ['понедельник', 'вторник', 'среда', 'четверг', 'пятница', 'суббота', 'воскресенье'];
const weekdaysShort = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

/// The form of a Russian word after [n]: "фильм", "фильма", "фильмов".
String counted(int n, String one, String few, String many) {
  final d = n % 10, h = n % 100;
  return d == 1 && h != 11 ? one : d >= 2 && d <= 4 && (h < 12 || h > 14) ? few : many;
}
