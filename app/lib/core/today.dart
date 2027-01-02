import 'dart:math';

import 'package:flutter/foundation.dart';

import 'evening.dart';
import 'library.dart';
import 'models.dart';
import 'providers/site_provider.dart';
import 'site.dart';

String dayKey(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

List<MediaItem> _items(Object? l) =>
    [if (l is List) for (final m in l.whereType<Map>()) MediaItem.fromJson(m.cast<String, dynamic>())];

/// A sheet of the calendar for each day: the films that came to the site since it was last looked at. The
/// site gives no dates, so each film is put on the day this device first saw it.
class NewFilms extends ChangeNotifier {
  NewFilms._();
  static final shared = NewFilms._();
  static const _sheets = 14, _first = 6, _seenMost = 600;

  String? _of;
  final _days = <String, List<MediaItem>>{};
  List<String> _seen = [];
  String get _key => SiteClient.provider.cacheKey('new_films');

  void _load() {
    if (_of == _key) return;
    _of = _key;
    _days.clear();
    final j = DiskStore.load(_key);
    _seen = [if (j is Map) for (final u in j['seen'] as List? ?? const []) '$u'];
    if (j is Map) {
      for (final e in (j['days'] as Map? ?? const {}).entries) {
        _days['${e.key}'] = _items(e.value);
      }
    }
  }

  /// The sheets there are, the latest first.
  List<(DateTime, List<MediaItem>)> get days {
    _load();
    final keys = _days.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final k in keys) (DateTime.parse(k), _days[k]!)];
  }

  /// [films]: what the site lists now, the newest first.
  void take(List<MediaItem> films, DateTime now) {
    _load();
    final seen = _seen.toSet(), fresh = [for (final m in films) if (!m.isSeries && seen.add(m.url)) m];
    if (fresh.isEmpty) return;
    // The very first look: everything is new then, and only the top of the list is.
    final shown = _seen.isEmpty ? fresh.take(_first).toList() : fresh;
    final key = dayKey(now);
    _days[key] = [...shown, ...?_days[key]];
    for (final old in (_days.keys.toList()..sort()).reversed.skip(_sheets).toList()) {
      _days.remove(old);
    }
    _seen = [..._seen, for (final m in fresh) m.url];
    if (_seen.length > _seenMost) _seen = _seen.sublist(_seen.length - _seenMost);
    DiskStore.save(_key, {'seen': _seen, 'days': {for (final e in _days.entries) e.key: [for (final m in e.value) m.toJson()]}});
    notifyListeners();
  }

  Future<void> read({bool quiet = true}) async {
    final path = SiteClient.provider == SiteProvider.kinogo ? EveningKind.film.kinogo : EveningKind.film.rezka;
    take((await SiteClient.shared.page('${SiteClient.base}$path', quiet: quiet)).cards, DateTime.now());
  }
}

/// The ten titles that stand first among the site's popular ones, and how they moved since the day before.
class Chart extends ChangeNotifier {
  Chart._();
  static final shared = Chart._();
  static const size = 10;

  String? _of;
  List<MediaItem> _top = [];
  List<String> _before = [];
  String _day = '';
  String get _key => SiteClient.provider.cacheKey('chart');

  void _load() {
    if (_of == _key) return;
    _of = _key;
    final j = DiskStore.load(_key);
    _top = j is Map ? _items(j['top']) : [];
    _before = [if (j is Map) for (final u in j['before'] as List? ?? const []) '$u'];
    _day = j is Map ? '${j['day']}' : '';
  }

  List<MediaItem> get top {
    _load();
    return _top;
  }

  /// Places up (more than 0) or down since the day before; [size] + 1 for a newcomer, null when there is
  /// no day before yet.
  int? move(String url) {
    if (_before.isEmpty) return null;
    final was = _before.indexOf(url), now = _top.indexWhere((m) => m.url == url);
    return was < 0 ? size + 1 : was - now;
  }

  void take(List<MediaItem> list, DateTime now) {
    if (list.isEmpty) return;
    _load();
    final day = dayKey(now);
    if (_day != day && _top.isNotEmpty) _before = [for (final m in _top) m.url];
    _day = day;
    _top = list.sublist(0, min(size, list.length));
    DiskStore.save(_key, {'day': day, 'before': _before, 'top': [for (final m in _top) m.toJson()]});
    notifyListeners();
  }

  /// Looked at already today: one look a day is enough for the moves.
  bool get fresh {
    _load();
    return _day == dayKey(DateTime.now());
  }

  Future<void> read({bool quiet = true}) async {
    final kinogo = SiteClient.provider == SiteProvider.kinogo;
    // Where the site can be asked to sort, by what is watched now; else its own collection in its order.
    final p = kinogo && SiteClient.canSort
        ? await SiteClient.shared.category(EveningKind.film.kinogo, 1, sort: SiteSort.trending)
        : await SiteClient.shared.page('${SiteClient.base}${SiteClient.provider.rows.first.path}', quiet: quiet);
    take(p.cards, DateTime.now());
  }
}
