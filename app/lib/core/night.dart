import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'library.dart';
import 'models.dart';
import 'party.dart';
import 'providers/site_provider.dart';
import 'site.dart';
import 'stats.dart';
import 'suggest.dart';
import 'today.dart';

/// Movie night: a room with no film yet. The host's device deals the films, everyone says "want" or "pass" on
/// their own one, and the first that all want is the one to watch. Each counts the votes for themselves.
class MovieNight extends ChangeNotifier {
  MovieNight({WatchParty? party}) : _party = party ?? WatchParty.shared;
  static final shared = MovieNight();
  static const size = 7, _pause = Duration(milliseconds: 1800);

  final WatchParty _party;
  List<MediaItem> deck = const [];
  int turn = 0;
  bool host = false;

  /// Chosen: wanted by all, or ([all] false) by the most.
  MediaItem? match;
  bool all = false, nobody = false;

  /// Who takes part: an older app knows nothing of votes and is not waited for.
  final _inside = <String>{};
  final _votes = <String, Map<String, bool>>{};
  String _hostId = '';
  Timer? _next;

  bool get active => deck.isNotEmpty;
  bool get over => match != null || nobody;
  MediaItem? get film => turn < deck.length ? deck[turn] : null;
  Map<String, bool> get _now => _votes[film?.url] ?? const {};
  Set<String> get voters => {_party.me, for (final id in _inside) if (_party.members.containsKey(id)) id};
  bool? voted(String id) => _now[id];
  bool get mine => _now.containsKey(_party.me);

  /// Everyone said theirs: the votes are turned up. Alone it is no vote.
  bool get open => voters.length > 1 && voters.every(_now.containsKey);

  void listen() => _party.onNight = heard;

  Future<String> start(List<MediaItem> films) {
    listen();
    // The films are there at once; who joins while the connection is made asks for them.
    final code = _party.openEmpty();
    host = true;
    _deal(films);
    return code;
  }

  void _deal(List<MediaItem> films) {
    deck = films;
    turn = 0;
    match = null;
    nobody = all = false;
    _votes.clear();
    _tell();
    notifyListeners();
  }

  void again(List<MediaItem> films) => host ? _deal(films) : null;

  void _tell() => _party.send('night', {
        'deck': [for (final m in deck) m.toJson()],
        'turn': turn,
        'match': match?.url,
        'all': all,
        'nobody': nobody,
      });

  void vote(bool yes) {
    final f = film;
    if (f == null || over || mine) return;
    (_votes[f.url] ??= {})[_party.me] = yes;
    _party.send('night-vote', {'film': f.url, 'yes': yes});
    _count();
    notifyListeners();
  }

  void _count() {
    if (!host || over || !open || _next != null) return;
    _next = Timer(_pause, () {
      _next = null;
      go();
    });
  }

  /// The host's word: this film is settled, whoever has not voted.
  void go() {
    _next?.cancel();
    _next = null;
    final f = film;
    if (!host || over || f == null) return;
    final who = voters;
    if (who.length > 1 && who.every((id) => _now[id] == true)) {
      match = f;
      all = true;
    } else if (++turn >= deck.length) {
      int wanted(MediaItem m) => _votes[m.url]?.values.where((v) => v).length ?? 0;
      final best = deck.reduce((a, b) => wanted(b) > wanted(a) ? b : a);
      wanted(best) > 0 ? match = best : nobody = true;
    }
    _tell();
    notifyListeners();
  }

  @visibleForTesting
  void heard(String event, String from, Map p) {
    switch (event) {
      // Someone came or asks: the host says where things stand.
      case 'hello':
        if (host && active) _tell();
      case 'night' when !host:
        deck = [for (final m in (p['deck'] as List? ?? const []).whereType<Map>()) _safe(m)].whereType<MediaItem>().take(30).toList();
        turn = (p['turn'] as num?)?.toInt().clamp(0, deck.length) ?? 0;
        match = deck.where((m) => m.url == p['match']).firstOrNull;
        all = p['all'] == true;
        nobody = p['nobody'] == true;
        _hostId = from;
        _inside.add(from);
        if (p['turn'] == 0 && !over && _votes.length > 1) _votes.clear();
        _party.send('night-in', {});
      case 'night-in':
        _inside.add(from);
        _count();
      case 'night-vote':
        _inside.add(from);
        if (p['film'] is String) (_votes[p['film'] as String] ??= {})[from] = p['yes'] == true;
        _count();
      case 'left':
        _inside.remove(from);
        // The host left: the one longest in the room deals on.
        if (!host && active && from == _hostId && _party.leader) {
          host = true;
          _tell();
        }
        _count();
      default:
        return;
    }
    notifyListeners();
  }

  /// What comes from a room is only opened when it is a title of a catalogue the app has.
  static MediaItem? _safe(Map m) {
    final x = MediaItem.fromJson(m.cast<String, dynamic>()), u = Uri.tryParse(x.url);
    return u != null && u.hasScheme && SiteProvider.all.any((p) => p.base == u.origin) ? x : null;
  }

  /// The film for everyone in the room; each loads it for themselves.
  PartyState begin() {
    final m = match!;
    final s = PartyState(url: m.url, title: m.title, poster: m.poster, episode: '0-1', pos: 0, playing: true, from: _party.me);
    _party.publish(s, action: 'включил «${m.title}»');
    return s;
  }

  /// The film begins, or the viewer leaves.
  void end({bool film = false}) {
    _hostId = '';
    if (film && voters.length > 1) Stats.nightHeld();
    _next?.cancel();
    _next = null;
    deck = const [];
    host = false;
    turn = 0;
    match = null;
    nobody = all = false;
    _votes.clear();
    _inside.clear();
    notifyListeners();
  }

  /// Seven films nobody here has seen: by the host's taste, new ones and popular ones, mixed.
  static List<MediaItem> pick({Random? random}) {
    final own = Suggestions()..restore();
    final j = DiskStore.load(SiteClient.provider.cacheKey('home_flutter'));
    List<MediaItem> list(Object? v) => [if (v is List) for (final m in v.whereType<Map>()) MediaItem.fromJson(m.cast<String, dynamic>())];
    final home = j is Map ? [for (final r in (j['rows'] as Map? ?? const {}).values) ...list(r), ...list(j['latest']), ...list(j['carousel'])] : <MediaItem>[];
    own.choose(home, force: true);
    final r = random ?? Random(), had = <String>{}, out = <MediaItem>[];
    bool fits(MediaItem m) =>
        !m.isSeries && WatchHistory.shared.entry(m.url) == null && Library.shared.status(m.url) != WatchStatus.completed &&
        Library.shared.status(m.url) != WatchStatus.dropped && had.add(m.url);
    for (final (from, n) in [(own.forYou, 3), (own.newFilms, 2), (Chart.shared.top, 2), (home, size)]) {
      final some = [...from]..shuffle(r);
      out.addAll(some.where(fits).take(min(n, size - out.length)));
    }
    return out..shuffle(r);
  }
}
