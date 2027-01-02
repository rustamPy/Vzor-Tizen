import 'dart:async';
import 'dart:convert';

import 'diag.dart';
import 'imdb.dart';
import 'library.dart';
import 'models.dart';
import 'net.dart';
import 'pictures.dart';

/// What the open base Cinemeta knows about a title and the sites do not: when each episode came out, a
/// still of each, and the trailers. Asked for titles that are opened or followed, and kept.
class Facts {
  Facts({this.id = '', this.ended = false, this.trailers = const [], this.episodes = const {}, required this.read});

  /// The title's number at IMDb; empty: not found there.
  final String id;

  /// A series with no more episodes to come.
  final bool ended;

  /// At YouTube, the best first.
  final List<String> trailers;

  /// "season-number", as [Episode.id] → when it came out, in minutes since 1970.
  final Map<String, int> episodes;
  final int read;

  static int get _now => DateTime.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;

  /// The still of an episode, empty when the base does not have it.
  String still(String episode) {
    final at = episode.split('-');
    return at.length == 2 && episodes.containsKey(episode) ? 'https://episodes.metahub.space/$id/${at[0]}/${at[1]}/w780.jpg' : '';
  }

  DateTime? aired(String episode) => switch (episodes[episode]) {
        null => null,
        final m => DateTime.fromMillisecondsSinceEpoch(m * Duration.millisecondsPerMinute),
      };

  static (int, int) _place(String episode) {
    final at = episode.split('-');
    return (int.tryParse(at.first) ?? 0, int.tryParse(at.last) ?? 0);
  }

  static int inOrder(String a, String b) {
    final x = _place(a), y = _place(b);
    return x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2);
  }

  /// The episodes that are out by [now], in order.
  List<String> out(DateTime now) =>
      [for (final e in episodes.keys) if (!aired(e)!.isAfter(now)) e]..sort(inOrder);

  /// The one after [episode], when it is out.
  String? next(String episode, DateTime now) => out(now).where((e) => inOrder(e, episode) > 0).firstOrNull;

  Map<String, dynamic> toJson() => {'id': id, 'ended': ended, 'trailers': trailers, 'episodes': episodes, 'read': read};
  factory Facts.fromJson(Map j) => Facts(
        id: '${j['id'] ?? ''}',
        ended: j['ended'] == true,
        trailers: [for (final t in j['trailers'] as List? ?? const []) '$t'],
        episodes: {for (final e in (j['episodes'] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toInt()},
        read: (j['read'] as num?)?.toInt() ?? 0,
      );

  /// From the base's answer about the title [id].
  factory Facts.parse(String id, Map meta, {int? read}) {
    final episodes = <String, int>{};
    for (final v in (meta['videos'] as List? ?? const []).whereType<Map>()) {
      final season = v['season'], number = v['number'] ?? v['episode'];
      final at = DateTime.tryParse('${v['released'] ?? v['firstAired'] ?? ''}');
      if (season is! num || number is! num || season < 1 || at == null) continue; // 0: specials, which no site lists so
      episodes['${season.toInt()}-${number.toInt()}'] = at.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;
    }
    return Facts(
      id: id,
      ended: '${meta['status']}' == 'Ended',
      trailers: [
        for (final t in (meta['trailers'] as List? ?? const []).whereType<Map>())
          if (RegExp(r'^[\w-]{11}$').hasMatch('${t['source']}')) '${t['source']}',
      ].take(4).toList(),
      episodes: episodes,
      read: read ?? _now,
    );
  }

  // ---- kept

  static const _max = 200;
  static Map<String, Facts>? _all;
  static Map<String, Facts> get _kept {
    if (_all != null) return _all!;
    final j = DiskStore.load('facts');
    final all = <String, Facts>{};
    if (j is Map) {
      for (final e in j.entries) {
        if (e.value is Map) all['${e.key}'] = Facts.fromJson(e.value as Map);
      }
    }
    return _all = all;
  }

  static Facts? known(String url) => _kept[url];

  static void keep(String url, Facts f) {
    _kept
      ..remove(url)
      ..[url] = f;
    while (_kept.length > _max) {
      _kept.remove(_kept.keys.first);
    }
    DiskStore.save('facts', {for (final e in _kept.entries) e.key: e.value.toJson()});
  }

  static Future<Facts> _ask(MediaItem m) async {
    var id = Imdb.shared.id(m.url), series = m.isSeries;
    if (id.isEmpty) {
      final found = await Pictures.imdb(m.title, m.year);
      if (found == null) return Facts(read: _now);
      id = found.id;
      series = found.series;
    }
    final r = await Net.get('https://v3-cinemeta.strem.io/meta/${series ? 'series' : 'movie'}/$id.json', timeout: const Duration(seconds: 10));
    if (r.status == 404) return Facts(id: id, read: _now);
    if (r.status != 200) throw 'HTTP ${r.status}';
    return Facts.parse(id, (jsonDecode(r.body) as Map)['meta'] as Map? ?? const {});
  }

  /// Another one in tests.
  static Future<Facts> Function(MediaItem m) look = _ask;
  static final _asked = <String, Future<Facts?>>{};

  /// The facts about [m], read anew when older than [age]; the ones kept when that fails.
  static Future<Facts?> find(MediaItem m, {Duration age = const Duration(days: 3)}) {
    final had = known(m.url);
    if (had != null && _now - had.read < (had.ended ? const Duration(days: 30) : age).inMinutes) return Future.value(had);
    return _asked[m.url] ??= () async {
      try {
        final f = await look(m);
        keep(m.url, f);
        return f;
      } catch (e) {
        Diag.log('facts', 'failed', {'error': '$e'.split('\n').first});
        return had;
      } finally {
        unawaited(_asked.remove(m.url));
      }
    }();
  }
}
