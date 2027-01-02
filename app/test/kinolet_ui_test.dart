import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kinolet/core/tizen.dart';
import 'package:kinolet/core/detail_cache.dart';
import 'package:kinolet/core/ai_search.dart';
import 'package:kinolet/core/evening.dart';
import 'package:kinolet/core/facts.dart';
import 'package:kinolet/core/imdb.dart';
import 'package:kinolet/core/models.dart';
import 'package:kinolet/core/library.dart';
import 'package:kinolet/core/new_episodes.dart';
import 'package:kinolet/core/night.dart';
import 'package:kinolet/core/party.dart';
import 'package:kinolet/core/today.dart';
import 'package:kinolet/core/people.dart';
import 'package:kinolet/core/phone_login.dart';
import 'package:kinolet/core/profile.dart';
import 'package:kinolet/core/premium.dart';
import 'package:kinolet/core/settings.dart';
import 'package:kinolet/core/providers/site_provider.dart';
import 'package:kinolet/main.dart';
import 'package:kinolet/ui/avatar.dart';
import 'package:kinolet/ui/detail.dart';
import 'package:kinolet/ui/episodes_screen.dart';
import 'package:kinolet/ui/evening_screen.dart';
import 'package:kinolet/ui/home.dart';
import 'package:kinolet/ui/library_screen.dart';
import 'package:kinolet/ui/night_screen.dart';
import 'package:kinolet/ui/stats_screen.dart';
import 'package:kinolet/ui/today_screen.dart';
import 'package:kinolet/ui/people_screen.dart';
import 'package:kinolet/ui/phone_login.dart';
import 'package:kinolet/ui/player_host.dart';
import 'package:kinolet/ui/player_look.dart' show PlayerLook;
import 'package:kinolet/ui/rail.dart';
import 'package:kinolet/ui/settings_screen.dart';
import 'package:kinolet/ui/shuffle.dart';
import 'package:kinolet/ui/theme.dart';
import 'package:kinolet/ui/tv_home.dart';
import 'package:kinolet/ui/tv_keys.dart';
import 'package:kinolet/ui/widgets.dart';

/// Walks the app in Kinolet's design with a remote, on invented titles and with no network.
/// KINOLET_SHOTS=folder writes every screen there; KINOLET_ART=folder of pictures NN.webp fills the covers.
final shots = Platform.environment['KINOLET_SHOTS'], art = Platform.environment['KINOLET_ART'];
final _all = GlobalKey();
late Directory _dir;
HttpServer? _pictures;

const up = LogicalKeyboardKey.arrowUp, down = LogicalKeyboardKey.arrowDown;
const left = LogicalKeyboardKey.arrowLeft, right = LogicalKeyboardKey.arrowRight, ok = LogicalKeyboardKey.select;

const _names = [
  'Долгий меридиан', 'Город тихих часов', 'Призраки верхних улиц', 'Хозяева ринга', 'Зелёный час', 'Бумажный горизонт',
  'Последний паром на остров Северных ветров', 'Камень и перо', 'Утонувший колокол', 'Оазис девять', 'Берёза и кость', 'Коридор девять', //
];

class _Paths extends PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => _dir.path;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir.path;
  @override
  Future<String?> getTemporaryPath() async => _dir.path;
}

/// Only this computer: a test never asks the real site.
class _Offline extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context)
    ..connectionFactory = (uri, _, _) =>
        uri.host == '127.0.0.1' ? Socket.startConnect(uri.host, uri.port) : throw const SocketException('offline');
}

/// What "Что посмотреть" chooses among, with no network to ask.
class _Films extends EveningSource {
  /// The neural network thinks until then.
  Completer<void>? ready;

  @override
  Future<PageData> section(String path, int n, SiteSort sort) async => PageData(
      cards: [for (var i = 0; i < 24; i++) MediaItem.fromJson({..._item(200 + i), 'year': '2015', 'kp': '8.${i % 10}'})], carousel: const [], next: false);
  @override
  Future<String> ask(String system, String question) async {
    await ready?.future;
    return jsonEncode({'choices': [{'message': {'content': jsonEncode({'films': [
      for (var i = 0; i < 12; i++) {'ru': '$i', 'why': const ['Лингвист учится говорить с пришельцами, пока мир готовится к войне.', 'Старый проводник ведёт группу через перевал и находит чужой лагерь.', 'Следователь ищет убийцу, которого никто в городе не видел.', 'Космонавт остаётся один на станции и слышит чужой голос.'][i % 4]}]})}}]});
  }

  @override
  Future<MediaItem?> find(AiFilm f) async {
    final m = MediaItem.fromJson({..._item(200 + int.parse(f.ru)), 'year': '2015'});
    Imdb.shared.note(m.url, '7.${int.parse(f.ru) % 10}');
    return m;
  }
}

String _art(int i) => _pictures == null ? '' : 'http://127.0.0.1:${_pictures!.port}/${'${i % 72}'.padLeft(2, '0')}.webp';
String _url(int i) => 'https://example.test/$i.html';

Map<String, dynamic> _item(int i) => {
      'url': _url(i),
      'title': _names[i % _names.length],
      'year': i.isEven ? '${2010 + i % 16}' : '1-2 сезон',
      'poster': _art(i),
      'genre': 'драма, приключения',
      'kp': '${5 + i % 5}.${i % 10}',
      'summary': 'Когда на хребте гаснет последний огонь, старый проводник соглашается на ещё один переход и узнаёт, что тропу всё это время кто-то держал открытой.',
    };

void _seed() {
  final now = nowRef();
  void save(String name, Object v) => File('${_dir.path}/Kinolet/$name.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(v));
  save('home_flutter', {
    'carousel': [for (var i = 0; i < 5; i++) _item(i)],
    'latest': [for (var i = 5; i < 20; i++) _item(i)],
    'rows': {
      for (final (r, path) in ['/collections/35-populjarnye-filmy/', '/collections/2-populjarnye-serialy/', '/serialy/'].indexed)
        path: [for (var i = 0; i < 12; i++) _item(20 + r * 12 + i)],
    },
  });
  save('history2', [
    for (var i = 1; i < 5; i++)
      {
        'media': _item(i), 'position': 600.0 * i, 'duration': 5400.0, 'updated': now - i, //
        'episode': {'season': i.isEven ? 0 : 1, 'number': '$i', 'title': _names[i], 'sources': []},
      },
  ]);
  save('library', {
    for (var i = 0; i < 9; i++)
      _url(i): {'media': _item(i), 'status': WatchStatus.values[i % 4].name, 'kind': 'movie', 'added': now - i, 'updated': now - i, 'stars': i == 0 ? 0 : i + 2},
  });
  save('pictures', {
    'v': 1,
    'p': {
      for (var i = 0; i < 5; i++)
        if (i != 2 && _pictures != null) _url(i): {'w': _art(i), 's': [for (var n = 40; n < 46; n++) [_art(n), _art(n)]]},
    },
  });
  File('${_dir.path}/details.json').writeAsStringSync(jsonEncode({
    for (var i = 0; i < 5; i++)
      _url(i): {
        ..._item(i), 'country': 'Исландия', 'director': 'Ян Берг', 'quality': 'WEB-DL', 'imdb': '7.9', 'age': 16, 'players': [], //
        'actors': 'Мара Эллисон, Томас Линд, Анук Феррер',
        'cast': [for (final n in ['Мара Эллисон', 'Томас Линд', 'Анук Феррер']) {'name': n, 'path': '/x/$n/'}],
        'related': [for (var n = 30; n < 40; n++) _item(n)],
      },
  }));
}

extension on WidgetTester {
  Future<void> settle([int ms = 900]) async {
    for (var i = 0; i < ms; i += 100) {
      await pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open({Size px = const Size(1920, 1080), double dpr = 1.6, bool tv = true}) async {
    view.physicalSize = px;
    view.devicePixelRatio = dpr;
    Orientation2.tv = tv;
    addTearDown(() {
      view.reset();
      Orientation2.tv = false;
    });
    await pumpWidget(RepaintBoundary(key: _all, child: const KinoletApp()));
    await settle(3200); // the opening animation too
  }

  Future<void> remote(List<LogicalKeyboardKey> keys, {int then = 700}) async {
    for (final k in keys) {
      await sendKeyEvent(k);
      await pump(const Duration(milliseconds: 60));
    }
    await settle(then);
  }

  /// To [f] by the arrows alone, from wherever the remote is, and OK on it.
  Future<void> go(Finder f) async {
    FocusNode at() => FocusManager.instance.primaryFocus!;
    bool on() => f.evaluate().isNotEmpty && at().rect.contains(getRect(f.first).center);
    for (var i = 0; i < 40 && !on(); i++) {
      final d = getRect(f.first).center - at().rect.center;
      final was = at();
      await remote([d.dx.abs() > 260 || d.dy.abs() < at().rect.height / 2 ? (d.dx > 0 ? right : left) : (d.dy > 0 ? down : up)], then: 100);
      if (at() == was) await remote([d.dy > 0 ? down : up], then: 100);
    }
    expect(on(), isTrue, reason: 'reached $f');
    await remote([ok], then: 200);
  }

  Future<void> back() async {
    await binding.handlePopRoute();
    await settle(600);
  }

  /// Leaves the app and lets its timers run out.
  Future<void> close() async {
    await pumpWidget(const SizedBox());
    for (final x in _ticks) {
      x.cancel();
    }
    _ticks.clear();
    await pump(const Duration(minutes: 2));
  }

  Future<void> shot(String name) async {
    expect(takeException(), isNull, reason: name);
    if (shots == null) return;
    // Pictures come and are decoded outside the test's clock.
    for (var i = 0; i < 4; i++) {
      await runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await settle(300);
    }
    await runAsync(() async {
      final im = await (_all.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.2);
      final b = await im.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(b!.buffer.asUint8List());
    });
  }
}

bool _railHas(WidgetTester t) => t.widget<SideRail>(find.byType(SideRail)).scope.hasFocus;

/// The app's own services tick for as long as it lives; a test has to stop them.
final _ticks = <Timer>[];

void _walk(String name, Future<void> Function(WidgetTester t) body) => testWidgets(
      name,
      (t) => runZoned(
        () => body(t),
        zoneSpecification: ZoneSpecification(createPeriodicTimer: (_, parent, zone, every, f) {
          final x = parent.createPeriodicTimer(zone, every, f);
          _ticks.add(x);
          return x;
        }),
      ),
    );

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    HttpOverrides.global = _Offline();
    _dir = Directory.systemTemp.createTempSync('kinolet-ui');
    PathProviderPlatform.instance = _Paths();
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(appName: 'Kinolet', packageName: 'x', version: '1.0.0', buildNumber: '1', buildSignature: '');
    for (final c in ['com.llfbandit.app_links/messages', 'kinolet/app']) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
    if (art != null) {
      _pictures = await HttpServer.bind('127.0.0.1', 0);
      _pictures!.listen((r) async {
        final f = File('$art${r.uri.path}');
        if (!f.existsSync()) r.response.statusCode = 404;
        if (f.existsSync()) await r.response.addStream(f.openRead());
        await r.response.close();
      });
    }
    // The real letters: the test's own are far wider, and every page would be longer.
    for (final (family, files) in [
      ('Sofia Sans', ['SofiaSans-Regular', 'SofiaSans-SemiBold', 'SofiaSans-ExtraBold']),
      ('Sofia Sans Condensed', ['SofiaSansCondensed-Bold', 'SofiaSansCondensed-Black']),
    ]) {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await l.load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')
          ..addFont(rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf')))
        .load();
    _seed();
    await DiskStore.init();
    await DetailCache.load();
    KeyNav.init();
  });
  setUp(() {
    WatchHistory.shared.load();
    Library.shared.load();
  });
  tearDownAll(() async {
    await _pictures?.close(force: true);
    if (_dir.existsSync()) _dir.deleteSync(recursive: true);
  });

  _walk('home on a TV: the arrows, OK and Back', (t) async {
    await t.open();
    expect(find.byType(TvHome), findsOneWidget);
    // What was left unfinished stands first, and does not turn away by itself.
    await t.settle(10000);
    expect(find.text('Остановились здесь'), findsOneWidget);
    expect(find.text('Продолжить с 10:00'), findsOneWidget);
    await t.shot('tv-home');
    await t.remote([right, right, right]); // past the third button, the next featured title
    expect(find.text('Главное сегодня'), findsOneWidget);
    await t.shot('tv-home-next');
    // Down: the shelf's first card, its words above.
    await t.remote([down]);
    expect(find.text('Главное сегодня'), findsNothing);
    expect(find.text('1 из 4'), findsOneWidget);
    await t.shot('tv-continue');
    await t.remote([down]);
    expect(find.text('1 из 5'), findsOneWidget);
    await t.shot('tv-club');
    // The viewer's own shelves: nothing of the list or the history on them.
    await t.remote([down]);
    await t.shot('tv-for-you');
    final own = t.widget<TvHome>(find.byType(TvHome)).shelves.where((s) => s.title == 'Для тебя' || s.title.startsWith('Похоже на «')).toList();
    expect(own, hasLength(2));
    for (final s in own) {
      expect(s.items.length, greaterThanOrEqualTo(5));
      expect([for (final m in s.items) if (Library.shared.status(m.url) != null || WatchHistory.shared.entry(m.url) != null) m.title], isEmpty);
    }
    expect(find.text('1 из ${own.first.items.length}'), findsOneWidget);
    await t.remote([down]);
    await t.shot('tv-like');
    await t.remote([down, right, right]);
    expect(find.text('3 из 15'), findsOneWidget);
    await t.shot('tv-shelf');
    // OK opens the title, Back comes back to the same card.
    await t.remote([ok]);
    expect(find.byType(DetailScreen), findsOneWidget);
    await t.back();
    expect(find.byType(DetailScreen), findsNothing);
    expect(find.text('3 из 15'), findsOneWidget);
    // The card after the last one opens the whole section.
    await t.remote([down, for (var i = 0; i < 20; i++) right, ok]);
    expect(find.byType(SectionScreen), findsOneWidget);
    await t.back();
    // Back goes up to the featured title before anything else.
    await t.back();
    expect(find.text('Главное сегодня'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.close();
  });

  _walk('what to watch: the wishes, the shuffle, five titles, five others', (t) async {
    final source = Evening.source;
    addTearDown(() => Evening.source = source);
    final films = _Films();
    Evening.source = films;
    List<String> five() => [for (final m in t.widget<Deck>(find.byType(Deck)).five!) m.url];
    await t.open();
    await t.remote([right, right, right, ok]);
    expect(find.byType(EveningScreen), findsOneWidget);
    await t.shot('tv-evening');
    await t.go(find.widgetWithText(ChoiceChip, 'Драма'));
    await t.go(find.widgetWithText(ChoiceChip, 'Ужасы'));
    for (final g in ['Драма', 'Ужасы']) {
      expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, g)).selected, isTrue);
    }
    await t.go(find.widgetWithText(ChoiceChip, '2010-е'));
    await t.go(find.widgetWithText(ChoiceChip, 'От 7'));
    await t.shot('tv-evening-wishes');
    // The cards are shuffled for as long as it takes.
    films.ready = Completer();
    await t.go(find.text('Перемешать'));
    await t.settle(1200);
    await t.shot('tv-evening-riffle');
    await t.settle(1300);
    await t.shot('tv-evening-flight');
    await t.settle(9000);
    expect(find.text('Подбираю по твоему вкусу'), findsOneWidget);
    // Back takes the cards away, and a late answer with them.
    await t.back();
    expect(find.text('Что посмотреть'), findsOneWidget);
    films.ready!.complete();
    await t.settle(5000);
    expect(find.text('Смотри сегодня'), findsNothing);
    films.ready = null;
    // OK again at once: the button kept the remote.
    await t.remote([ok], then: 6000);
    await t.shot('tv-evening-deal');
    await t.settle(6000);
    expect(find.text('Смотри сегодня'), findsOneWidget);
    await t.shot('tv-evening-top');
    final before = five();
    expect(before.toSet(), hasLength(5));
    // The remote is on "watch": the title's page, and Back to the five.
    await t.remote([ok]);
    expect(find.byType(DetailScreen), findsOneWidget);
    await t.back();
    expect(find.text('Смотри сегодня'), findsOneWidget);
    // Down to the other places, and the last of them opens too.
    await t.remote([down, right, right, right, right]);
    await t.shot('tv-evening-fifth');
    await t.remote([ok]);
    expect(t.widget<DetailScreen>(find.byType(DetailScreen)).item.url, before[4]);
    await t.back();
    await t.go(find.text('Перемешать ещё'));
    await t.settle(12000);
    expect(find.text('Смотри сегодня'), findsOneWidget);
    expect(five().toSet().intersection(before.toSet()), isEmpty);
    // Back: the wishes first, then the main page.
    await t.back();
    expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Драма')).selected, isTrue);
    await t.back();
    expect(find.byType(TvHome), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.close();
  });

  _walk('what to watch on a weak TV: no motion, the same five', (t) async {
    final source = Evening.source, light = Tizen.light;
    addTearDown(() {
      Evening.source = source;
      Tizen.light = light;
    });
    Evening.source = _Films();
    Tizen.light = true;
    await t.open(px: const Size(1920, 1080), dpr: 2); // as Android TVs are
    await t.remote([right, right, right, ok]);
    await t.shot('tv-evening-weak');
    await t.remote([ok], then: 1500);
    expect(find.text('Смотри сегодня'), findsOneWidget);
    await t.shot('tv-evening-weak-top');
    await t.remote([ok]);
    expect(find.byType(DetailScreen), findsOneWidget);
    await t.close();
  });

  _walk('what to watch on a phone', (t) async {
    final source = Evening.source;
    addTearDown(() => Evening.source = source);
    Evening.source = _Films();
    await t.open(px: const Size(1170, 2532), dpr: 3, tv: false);
    openEvening(t.element(find.byType(Scaffold).first));
    await t.settle();
    await t.shot('phone-evening');
    await t.ensureVisible(find.text('Перемешать'));
    await t.settle();
    await t.tap(find.text('Перемешать'));
    await t.settle(2000);
    await t.shot('phone-evening-shuffle');
    await t.settle(6000);
    expect(find.byType(PosterCard), findsNWidgets(5));
    await t.shot('phone-evening-top');
    await t.close();
  });

  _walk('the club: new episodes, the calendar, the chart, the statistics', (t) async {
    final now = DateTime.now(), m = MediaItem.fromJson(_item(1)), was = Library.shared.entries[m.url];
    DateTime day(int n) => DateTime(now.year, now.month, now.day + n);
    Library.shared.set(m, WatchStatus.watching);
    WatchHistory.shared.progress['${m.url}#1-1'] = EpisodeProgress(position: 3600, duration: 3600, updated: nowRef());
    addTearDown(() {
      if (was != null) Library.shared.entries[m.url] = was;
      WatchHistory.shared.progress.remove('${m.url}#1-1');
      NewEpisodes.shared.mute(m.url, false);
    });
    Facts.keep(m.url, Facts.parse('tt1', {
      'videos': [for (var i = 1; i < 6; i++) {'season': 1, 'number': i, 'released': day(i - 3).toIso8601String()}],
    }));
    NewFilms.shared
      ..take([for (var i = 60; i < 80; i += 2) MediaItem.fromJson(_item(i))], day(-1))
      ..take([for (var i = 80; i < 96; i += 2) MediaItem.fromJson(_item(i))], now);
    Chart.shared
      ..take([for (var i = 100; i < 120; i += 2) MediaItem.fromJson(_item(i))], day(-1))
      ..take([for (final i in [102, 100, 104, 130, 106, 108, 112, 110, 114, 116]) MediaItem.fromJson(_item(i))], now);
    await t.open();
    // The episode was seen to its end: the next one is offered.
    expect(find.text('Смотреть 2 серию'), findsOneWidget);
    await t.shot('tv-home-next-episode');
    await t.remote([down, down]);
    expect(find.text('1 из 6'), findsOneWidget);
    await t.shot('tv-club-all');
    await t.remote([ok]);
    expect(find.byType(EpisodesScreen), findsOneWidget);
    expect(find.text('сегодня'), findsOneWidget);
    await t.shot('tv-episodes');
    await t.go(find.text('Какие сериалы отслеживать'));
    await t.settle();
    await t.remote([ok]);
    expect(NewEpisodes.shared.muted, {m.url});
    await t.shot('tv-episodes-choice');
    await t.remote([ok]);
    await t.back();
    await t.back();
    expect(find.byType(TvHome), findsOneWidget);
    await t.remote([right, ok]);
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(find.byType(PosterCard), findsNWidgets(8));
    await t.shot('tv-today');
    await t.go(find.textContaining('Вчера'));
    await t.settle();
    expect(find.byType(PosterCard), findsNWidgets(6));
    await t.back();
    await t.remote([right, ok]);
    expect(find.byType(ChartScreen), findsOneWidget);
    expect(find.text('новый'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('выше на')), findsOneWidget);
    await t.shot('tv-chart');
    await t.remote([right, ok]);
    expect(t.widget<DetailScreen>(find.byType(DetailScreen)).item.url, _url(100));
    await t.back();
    await t.back();
    await t.remote([right, right, right, ok]);
    expect(find.byType(StatsScreen), findsOneWidget);
    await t.shot('tv-stats');
    await t.back();
    expect(find.byType(TvHome), findsOneWidget);
    await t.close();
  });

  _walk('movie night: the votes, the curtains, out of the room with Back', (t) async {
    final n = MovieNight.shared, party = WatchParty.shared;
    await t.open();
    openNight();
    await t.settle();
    await t.shot('tv-night');
    await t.remote([ok]);
    expect([n.deck.length, n.host, party.active], [7, true, true]);
    await t.shot('tv-night-alone');
    for (final (id, name) in [('a', 'Марк'), ('b', 'Лена'), ('c', 'Тим')]) {
      party.members[id] = PartyMember(id, name, DateTime.now().millisecondsSinceEpoch + 1);
      n.heard('night-in', id, {});
    }
    void say(String id, bool yes) => n.heard('night-vote', id, {'film': n.film!.url, 'yes': yes});
    final first = n.film!.url;
    say('a', true);
    await t.settle();
    expect(find.text('готово'), findsOneWidget); // not what was said
    await t.shot('tv-night-vote');
    await t.remote([right, ok]);
    expect(find.text('мимо'), findsOneWidget);
    say('b', true);
    say('c', false);
    await t.settle(2600);
    expect(n.film!.url, isNot(first));
    // The remote is on "want" again.
    await t.remote([ok]);
    for (final id in ['a', 'b', 'c']) {
      say(id, true);
    }
    await t.settle(5000);
    expect(find.text('Совпало: хотят все четверо'), findsOneWidget);
    await t.shot('tv-night-match');
    await t.remote([right, ok]);
    expect([n.turn, n.over], [0, false]);
    await t.back();
    expect([find.byType(NightScreen).evaluate().length, n.active, party.active], [0, false, false]);
    await t.close();
  });

  _walk('the new pages on a phone', (t) async {
    await t.open(px: const Size(1170, 2532), dpr: 3, tv: false);
    for (final (name, page) in [
      ('episodes', const EpisodesScreen()),
      ('today', const TodayScreen()),
      ('chart', const ChartScreen()),
      ('stats', const StatsScreen()),
      ('night', const NightScreen()),
    ]) {
      navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => page));
      await t.settle();
      await t.shot('phone-$name');
      if (name == 'night') {
        await t.tap(find.text('Собрать друзей'));
        await t.settle();
        await t.shot('phone-night-vote');
      }
      await t.back();
    }
    await t.close();
  });

  _walk('HDRezka: paid titles have a star, and the menu button hides them', (t) async {
    final p = Premium.shared, was = p.look;
    p.pace = const Duration(milliseconds: 20);
    String url(int i) => 'https://rezka.ag/films/drama/${1000 + i}-film-2026.html';
    p.look = (u) async => int.parse(RegExp(r'/(\d+)-').firstMatch(u)![1]!) % 3 == 1; // 1000, 1003…
    Settings.shared.site = SiteProvider.rezka;
    addTearDown(() {
      p.look = was;
      Settings.shared.site = SiteProvider.kinogo;
    });
    File('${_dir.path}/Kinolet/${SiteProvider.rezka.cacheKey('home_flutter')}.json').writeAsStringSync(jsonEncode({
      'latest': [for (var i = 0; i < 12; i++) {..._item(i), 'url': url(i)}],
    }));
    await t.open();
    List<TvShelf> shelves() => t.widget<TvHome>(find.byType(TvHome)).shelves;
    TvShelf latest() => shelves().firstWhere((s) => s.title == 'Новинки на сайте');
    expect(latest().items, hasLength(12));
    for (var i = 0; i < 6 && find.text('1 из 12').evaluate().isEmpty; i++) {
      await t.remote([down]);
    }
    expect([for (var i = 0; i < 4; i++) p.paid(url(i))], [true, false, false, true]);
    expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Нужна подписка Premium'), findsWidgets);
    await t.shot('tv-premium');
    // Left to the menu, down to its last item.
    for (var i = 0; i < 12 && !_railHas(t); i++) {
      await t.remote([left], then: 100);
    }
    expect(_railHas(t), isTrue);
    await t.remote([for (var i = 0; i < 8; i++) down]);
    await t.shot('tv-premium-menu');
    await t.remote([ok]);
    expect(p.hide, isTrue);
    expect(find.text('Вернуть Premium'), findsOneWidget);
    expect([for (final m in latest().items) m.url], [for (var i = 0; i < 12; i++) if (i % 3 != 0) url(i)]);
    expect(_railHas(t), isTrue);
    await t.remote([ok]);
    expect(p.hide, isFalse);
    expect(latest().items, hasLength(12));
    await t.close();
  });

  _walk('OK held on a card of "continue watching" offers to take it out', (t) async {
    await t.open();
    await t.remote([down]);
    await t.sendKeyDownEvent(ok);
    await t.sendKeyRepeatEvent(ok);
    await t.sendKeyRepeatEvent(ok);
    await t.sendKeyUpEvent(ok);
    await t.settle();
    expect(find.text('Убрать из истории?'), findsOneWidget);
    expect(find.byType(DetailScreen), findsNothing);
    await t.close();
  });

  _walk('the rail opens with Left, every section opens with OK', (t) async {
    await t.open();
    await t.remote([left]);
    expect(_railHas(t), isTrue);
    await t.shot('tv-rail');
    await t.remote([right]);
    expect(_railHas(t), isFalse);
    // Search: the remote goes into the page; its own keys type into the field.
    await t.remote([left, down, ok]);
    expect(_railHas(t), isFalse);
    expect(find.byType(TvKeys), findsOneWidget);
    Focus.of(t.element(find.text('Б'))).requestFocus();
    await t.pump();
    await t.remote([ok, left, ok]);
    expect(t.widget<TextField>(find.byType(TextField).first).controller!.text, 'ба');
    await t.shot('tv-search');
    await t.remote([left]);
    expect(_railHas(t), isTrue);
    await t.remote([down, ok]);
    expect(find.byType(LibraryScreen), findsOneWidget);
    await t.shot('tv-library');
    await t.remote([left], then: 300);
    for (var i = 0; i < 12 && !_railHas(t); i++) {
      await t.remote([left], then: 100);
    }
    expect(_railHas(t), isTrue);
    await t.remote([down, down, ok]); // past the downloads, which a Samsung TV does not have
    expect(find.byType(SettingsScreen), findsOneWidget);
    await t.remote([down, down]);
    await t.shot('tv-settings');
    await t.back();
    expect(find.byType(TvHome), findsOneWidget);
    await t.close();
  });

  _walk('signing in on a TV: the code beside the form, the remote in the form', (t) async {
    await t.open();
    final l = await t.runAsync(() => PhoneLogin.start(at: InternetAddress.loopbackIPv4));
    PhoneLoginBeside.login = () async => l;
    addTearDown(() => PhoneLoginBeside.login = PhoneLogin.start);
    Navigator.of(t.element(find.byType(TvHome))).push(MaterialPageRoute<void>(builder: (_) => const AccountScreen()));
    await t.settle();
    final qr = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is QrPainter);
    expect(l, isNotNull);
    final code = t.getRect(qr), mail = t.getRect(find.byType(TextField).first);
    expect(code.right, lessThan(mail.left));
    expect(code.bottom, lessThan(t.view.physicalSize.height / t.view.devicePixelRatio), reason: 'whole on the screen');
    await t.shot('tv-sign-in');
    // The form is as before: down to its buttons, OK opens the new account's, where the code is not.
    FocusNode? last;
    for (var i = 0; i < 8 && FocusManager.instance.primaryFocus != last; i++) {
      last = FocusManager.instance.primaryFocus;
      await t.remote([down], then: 300);
    }
    await t.remote([ok]);
    expect(find.text('Год рождения'), findsNothing);
    expect(qr, findsNothing);
    expect(find.descendant(of: find.byWidget(FocusManager.instance.primaryFocus!.context!.widget), matching: find.text('У меня уже есть аккаунт')), findsOneWidget,
        reason: 'the remote stays on its button');
    await t.shot('tv-sign-up');
    await t.back();
    expect(find.byType(TvHome), findsOneWidget);
    await t.close();
  });

  _walk('the profile on a TV: the nick, the picture and its colour with the remote', (t) async {
    await t.open();
    addTearDown(() {
      Profile.shared.setNick('');
      Profile.shared.setAvatar('');
    });
    editProfile(t.element(find.byType(TvHome)));
    await t.settle();
    expect(find.text('Фото'), findsNothing); // a TV has none to choose from
    final go = t.go;
    await go(find.text('Иконка'));
    await go(find.byIcon(avatarIcons[3]));
    await t.shot('tv-profile');
    final blue = find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).color == avatarColors[2] && w.constraints?.maxWidth == 30);
    await go(blue);
    for (final c in ['А', 'Н', 'Я']) {
      await go(find.text(c));
    }
    expect(find.text('Аня'), findsOneWidget);
    await go(find.text('Сохранить'));
    await t.settle();
    expect(Profile.shared.nick, 'Аня');
    expect(Profile.shared.avatar, 'p:3:2');
    // The menu at the left shows the same picture.
    expect(find.descendant(of: find.byType(SideRail), matching: find.byIcon(avatarIcons[3])), findsOneWidget);
    await t.shot('tv-profile-menu');
    expect(find.byType(TvHome), findsOneWidget);
    await t.close();
  });

  _walk('several people on a TV: a new one, their own list, back to the first, asked at launch', (t) async {
    // As main does it.
    await People.shared.load();
    await Settings.shared.load();
    await Profile.shared.load();
    await t.open();
    final mine = Library.shared.entries.length;
    expect(mine, greaterThan(0));
    Future<void> toPeople(String line) async {
      await t.remote([left, left, left]);
      expect(_railHas(t), isTrue);
      await t.remote([down, down, down, down, down], then: 200);
      for (var i = 0; i < 6 && find.byType(SettingsScreen).evaluate().isEmpty; i++) {
        await t.remote([ok]);
        if (find.byType(SettingsScreen).evaluate().isEmpty) await t.remote([left, up], then: 200);
      }
      await t.go(find.text(line));
      await t.settle();
      expect(find.byType(PeopleScreen), findsOneWidget);
    }

    await toPeople('Добавить профиль');
    await t.shot('tv-people-one');
    await t.back();
    expect(find.byType(PeopleScreen), findsNothing);
    await t.go(find.text('Добавить профиль'));
    await t.settle();
    await t.go(find.text('Добавить'));
    await t.settle();
    expect(find.text('Ник и картинка'), findsOneWidget);
    await t.go(find.text('Сохранить'));
    await t.settle();
    expect(find.byType(TvHome), findsOneWidget);
    expect(People.shared.now, isNotEmpty);
    expect(Library.shared.entries, isEmpty);
    expect(WatchHistory.shared.entries, isEmpty);
    expect(find.text('Продолжить просмотр'), findsNothing);
    final menu = find.descendant(of: find.byType(SideRail), matching: find.byType(Avatar));
    expect(t.widget<Avatar>(menu).avatar, People.shared.look(People.shared.now).avatar);
    expect(t.widget<Avatar>(menu).avatar, startsWith('p:'));
    await t.shot('tv-person-new');

    await toPeople('Сменить профиль');
    await t.shot('tv-people');
    await t.go(find.text('Без ника'));
    await t.settle();
    expect(People.shared.now, '');
    expect(Library.shared.entries.length, mine);
    expect(find.byType(TvHome), findsOneWidget);

    // Launched again: who is watching, before anything else.
    await t.pumpWidget(const SizedBox());
    await People.shared.load();
    await t.open();
    expect(find.byType(PeopleScreen), findsOneWidget);
    expect(find.byType(TvHome), findsNothing);
    await t.go(find.text('Зритель 2'));
    await t.settle();
    expect(find.byType(TvHome), findsOneWidget);
    expect(Library.shared.entries, isEmpty);

    // Taken away: the question first, with Cancel under the remote.
    await t.remote([left, left, left]);
    await t.remote([down, down, down, down, down], then: 200);
    for (var i = 0; i < 6 && find.byType(SettingsScreen).evaluate().isEmpty; i++) {
      await t.remote([ok]);
      if (find.byType(SettingsScreen).evaluate().isEmpty) await t.remote([left, up], then: 200);
    }
    await t.go(find.text('Удалить этот профиль'));
    await t.settle();
    await t.remote([ok]);
    expect(People.shared.ids.length, 2);
    await t.go(find.text('Удалить этот профиль'));
    await t.settle();
    await t.go(find.text('Удалить'));
    await t.settle();
    expect(People.shared.ids, ['']);
    expect(Library.shared.entries.length, mine);
    await t.close();
  });

  _walk('a title on a TV: down the page and back up', (t) async {
    await t.open();
    await t.remote([right, right, ok]); // all the episodes
    expect(find.byType(DetailScreen), findsOneWidget);
    await t.shot('tv-detail');
    Rect at() => FocusManager.instance.primaryFocus!.rect;
    final again = at();
    final ways = <Rect>[];
    for (var i = 0; i < 8; i++) {
      final before = FocusManager.instance.primaryFocus;
      await t.remote([down], then: 400);
      if (FocusManager.instance.primaryFocus == before) break;
      ways.add(at());
    }
    // Stars, actors, similar titles; the pictures too, when there are any.
    expect(ways.length, greaterThanOrEqualTo(_pictures == null ? 3 : 4), reason: 'the remote goes down the page');
    expect(ways.every((r) => r.top > 5 && r.bottom < 670), isTrue, reason: 'the one in hand and its frame stay in sight: $ways');
    await t.shot('tv-detail-down');
    for (var i = 0; i < 9; i++) {
      await t.remote([up], then: 400);
    }
    expect(at().top, lessThan(again.top), reason: 'and back up to the buttons');
    expect(at().top, greaterThan(300), reason: 'with the whole first screen in sight');
    await t.back();
    expect(find.byType(DetailScreen), findsNothing);
    // One with no wide picture: its cover.
    await t.remote([right, right, right, left, ok]);
    await t.shot('tv-detail-cover');
    await t.close();
  });

  _walk('the player, its sheets too, keeps its own look', (t) async {
    await t.open(tv: false);
    late BuildContext page, sheet;
    PlayerHost.open(Builder(builder: (c) => Scaffold(body: Text('film', key: ValueKey(page = c)))));
    await t.settle();
    showModalBottomSheet<void>(context: page, builder: (c) => Text('sheet', key: ValueKey(sheet = c)));
    await t.settle();
    const orange = Color(0xFFFF732E);
    for (final c in [page, sheet]) {
      expect(Theme.of(c).colorScheme.primary, orange);
      expect(Theme.of(c).textTheme.bodyMedium!.fontFamily, isNot(contains('Sofia')));
      expect(PlayerLook.around(c), isTrue);
    }
    expect(Theme.of(t.element(find.byType(HomeScreen, skipOffstage: false))).colorScheme.primary, K.amber);
    PlayerHost.close();
    await t.close();
  });

  for (final (name, px, dpr, tv) in [
    ('android-tv', const Size(1920, 1080), 2.0, true),
    ('desktop', const Size(2560, 1600), 2.0, false),
    ('phone', const Size(1170, 2532), 3.0, false),
  ]) {
    _walk('$name: home and a title fit', (t) async {
      Tizen.light = tv; // the Android TV build is the light one
      addTearDown(() => Tizen.light = false);
      await t.open(px: px, dpr: dpr, tv: tv);
      expect(find.byType(HomeScreen), findsOneWidget);
      await t.shot('$name-home');
      if (tv) {
        await t.remote([right, right, ok]);
      } else {
        await t.tap(find.text('Смотреть').first);
        await t.settle();
      }
      expect(find.byType(DetailScreen), findsOneWidget);
      await t.shot('$name-detail');
      await t.close();
    });
  }
}
