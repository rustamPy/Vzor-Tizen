import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'detail_cache.dart';
import 'diag.dart';
import 'models.dart';
import 'net.dart';
import 'pictures.dart';

/// What is found about a title: its rating, the link to its poster, its number at IMDb, how long it is.
typedef ImdbFound = ({String rating, String poster, String id, int minutes});

/// IMDb's ratings and posters for the cards. The sites' lists don't have them, and opening every title's page for
/// one made Kinogo check for robots: so a title is found at IMDb by its name and year, and its rating
/// taken from Cinemeta, an open base of films. IMDb's answer has the poster too, sharper than the site's
/// 220×330. Asked for the cards on screen only, and kept.
class Imdb extends ChangeNotifier {
  Imdb._();
  static final shared = Imdb._();

  static const _key = 'imdb.known', _max = 3000, _lanes = 3;
  static const _keptFor = Duration(days: 30), _noneFor = Duration(days: 3);

  SharedPreferences? _p;

  /// By the title's site and number: the rating (empty: none found), when it was read, in hours since
  /// 1970, the poster's name at IMDb, its number there (empty: none there, null: not asked yet), its length.
  final _known = <String, (String, int, String?, String?, int)>{};

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    try {
      for (final e in (jsonDecode(_p!.getString(_key) ?? '{}') as Map).entries) {
        final v = e.value as List; // two values before 1.2.4: no poster; three before 1.3.0
        _known['${e.key}'] = (
          v[0] as String, v[1] as int, v.length > 2 ? v[2] as String? : null, //
          v.length > 3 ? v[3] as String? : null, v.length > 4 ? v[4] as int : 0,
        );
      }
    } catch (_) {}
  }

  static String _id(String url) {
    final u = Uri.tryParse(url), n = RegExp(r'/(\d+)-[^/]*$').firstMatch(url)?[1];
    return n == null || u == null ? url : '${u.host.startsWith('rezka') ? 'r' : 'k'}$n';
  }

  static int get _now => DateTime.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerHour;

  /// The rating of the title at [url], empty when it has none or it is not known yet.
  String of(String url) {
    final r = _known[_id(url)]?.$1 ?? '';
    return r.isNotEmpty ? r : DetailCache.get(url)?.imdb ?? '';
  }

  static const _pictures = 'https://m.media-amazon.com/images/M/';

  /// The poster of the title at [url], [width] pixels wide; empty when there is none or it is not known yet.
  String poster(String url, {int width = 500}) {
    final name = _known[_id(url)]?.$3 ?? '';
    return name.isEmpty ? '' : '$_pictures$name._V1_UX${width}_.jpg';
  }

  /// The title's number at IMDb, empty when it has none or it is not known yet.
  String id(String url) => _known[_id(url)]?.$4 ?? '';

  /// The base was asked about its poster: what [poster] says is the last word.
  bool settled(String url) => _known[_id(url)]?.$3 != null;

  /// How long the title is, 0 when not known.
  int minutes(String url) => _known[_id(url)]?.$5 ?? 0;

  /// A wide picture of the title, found by its number at IMDb: IMDb itself gives none to apps.
  String wide(String url) {
    final n = id(url);
    return n.isEmpty ? '' : 'https://images.metahub.space/background/medium/$n/img';
  }

  /// The part of a poster's link that differs: thousands of them are kept.
  static String _name(String link) => RegExp('^${RegExp.escape(_pictures)}([\\w@,%-]+)\\.').firstMatch(link)?[1] ?? '';

  bool _old(String url) {
    final v = _known[_id(url)];
    return v == null || v.$3 == null || v.$4 == null || _now - v.$2 > (v.$1.isEmpty ? _noneFor : _keptFor).inHours;
  }

  /// What was read about the title at [url]; without [poster] the one known before stays.
  void note(String url, String rating, {String? poster, String? id, int? minutes}) {
    if (url.isEmpty) return;
    final r = (double.tryParse(rating.replaceAll(',', '.')) ?? 0) > 0 ? rating.replaceAll(',', '.') : '';
    final key = _id(url), was = _known.remove(key);
    final name = poster == null ? was?.$3 : _name(poster);
    _known[key] = (r, _now, name, id ?? was?.$4, minutes ?? was?.$5 ?? 0);
    while (_known.length > _max) {
      _known.remove(_known.keys.first);
    }
    if ((was?.$1 ?? '') != r || was?.$3 != name || id != null && id != (was?.$4 ?? '')) notifyListeners();
    if (_p == null) return;
    _save ??= Timer(const Duration(seconds: 3), () {
      _save = null;
      _p?.setString(_key, jsonEncode({for (final e in _known.entries) e.key: [e.value.$1, e.value.$2, e.value.$3, e.value.$4, e.value.$5]}));
    });
  }

  Timer? _save;

  // ---- asking

  static Future<ImdbFound> _ask(MediaItem m) async {
    final found = await Pictures.imdb(m.title, m.year);
    if (found == null) return (rating: '', poster: '', id: '', minutes: 0);
    final poster = found.poster ?? '';
    final r = await Net.get('https://v3-cinemeta.strem.io/meta/${found.series ? 'series' : 'movie'}/${found.id}.json',
        timeout: const Duration(seconds: 8));
    if (r.status == 404) return (rating: '', poster: poster, id: found.id, minutes: 0);
    if (r.status != 200) throw 'HTTP ${r.status}';
    final meta = (jsonDecode(r.body) as Map)['meta'] as Map?;
    return (rating: '${meta?['imdbRating'] ?? ''}', poster: poster, id: found.id, minutes: length('${meta?['runtime'] ?? ''}'));
  }

  /// "116 min", "1h56min", "1 h 56 min" in minutes; 0 when it says nothing.
  static int length(String said) {
    final m = RegExp(r'^(?:(\d+)\s*h)?\s*(?:(\d+)\s*min)?').firstMatch(said.trim());
    return (int.tryParse(m?[1] ?? '') ?? 0) * 60 + (int.tryParse(m?[2] ?? '') ?? 0);
  }

  /// A title's rating and poster, empty when there is none. Another one in tests.
  @visibleForTesting
  Future<ImdbFound> Function(MediaItem m) look = _ask;

  /// A film is playing: the line and the little memory of a TV are its own.
  bool Function() busy = () => false;

  /// The cards on screen that wait, and how many show the same title.
  final _wanted = <String, (MediaItem, int)>{};
  final _asked = <String, Future<void>>{};
  Timer? _next;
  int _failed = 0;

  /// Nothing is asked until then, whatever comes on screen: the line or the base is down.
  DateTime _rest = DateTime(0);

  Future<void> _get(MediaItem m) => _asked[m.url] ??= () async {
        try {
          final found = await look(m);
          note(m.url, found.rating, poster: found.poster, id: found.id, minutes: found.minutes);
          _failed = 0;
        } catch (e) {
          if (_failed > 14) _failed = 14;
          _rest = DateTime.now().add(Duration(seconds: 20 * ++_failed));
          Diag.log('imdb', 'failed', {'left': _wanted.length, 'error': '$e'});
        }
        _asked.remove(m.url);
      }();

  /// The ratings of [items] now, before the cards' turn; those not there in [patience] come later.
  /// A poster alone is asked for, but not waited for.
  Future<void> hurry(Iterable<MediaItem> items, {Duration patience = const Duration(seconds: 4)}) {
    final waited = <Future<void>>[];
    for (final m in items) {
      if (m.url.isEmpty || !_old(m.url)) continue;
      final rated = of(m.url).isNotEmpty, asked = _get(m);
      if (!rated) waited.add(asked);
    }
    return Future.wait(waited).timeout(patience, onTimeout: () => const []);
  }

  /// A card with [m] came on screen.
  void want(MediaItem m) {
    if (m.url.isEmpty || m.title.isEmpty || !_old(m.url)) return;
    _wanted[m.url] = (m, (_wanted[m.url]?.$2 ?? 0) + 1);
    _plan();
  }

  /// It left the screen: what was scrolled past is not asked for.
  void leave(MediaItem m) {
    final w = _wanted[m.url];
    if (w == null) return;
    w.$2 > 1 ? _wanted[m.url] = (w.$1, w.$2 - 1) : _wanted.remove(m.url);
    if (_wanted.isNotEmpty) return;
    _next?.cancel();
    _next = null;
  }

  void _plan() {
    if (_next != null || _wanted.isEmpty || _asked.length >= _lanes) return;
    final wait = busy() ? const Duration(seconds: 5) : _rest.difference(DateTime.now());
    // A moment first: cards that only fly by are gone by then.
    const least = Duration(milliseconds: 250);
    _next = Timer(wait > least ? wait : least, () {
      _next = null;
      if (busy()) return _plan();
      while (_wanted.isNotEmpty && _asked.length < _lanes) {
        final m = _wanted.remove(_wanted.keys.first)!.$1;
        if (_old(m.url)) unawaited(_get(m).whenComplete(_plan));
      }
    });
  }
}
