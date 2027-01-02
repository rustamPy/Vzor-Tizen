import 'package:flutter/foundation.dart';

import 'facts.dart';
import 'library.dart';
import 'models.dart';

/// An episode of a followed series, and the day it came out.
typedef NewEpisode = ({MediaItem media, String episode, DateTime at, bool watched});

/// The week of the series the viewer watches. The days are those of the first showing anywhere: the sites
/// have no dates, and may get an episode later.
class NewEpisodes extends ChangeNotifier {
  NewEpisodes._();
  static final shared = NewEpisodes._();

  static const _most = 40;

  /// Series the viewer does not want to hear about, by address.
  Set<String> get muted => _muted ??= {if (DiskStore.load('muted') case final List l) for (final x in l) '$x'};
  Set<String>? _muted;

  /// Another person's list is read from the disk again.
  void forget() => _muted = null;

  void mute(String url, bool on) {
    on ? muted.add(url) : muted.remove(url);
    DiskStore.save('muted', muted.toList());
    notifyListeners();
  }

  /// Watched now or to the end: that one may get a new season. Put off and dropped ones are not followed.
  static List<MediaItem> get candidates {
    final l = [
      for (final e in Library.shared.entries.values)
        if (e.media.isSeries && (e.status == WatchStatus.watching || e.status == WatchStatus.completed)) e,
    ]..sort((a, b) => b.updated.compareTo(a.updated));
    return [for (final e in l.take(_most)) e.media];
  }

  List<MediaItem> get followed => [for (final m in candidates) if (!muted.contains(m.url)) m];

  bool _reading = false;

  /// Asks about the followed series one after another; what is fresh enough is not asked for again.
  Future<void> read() async {
    if (_reading) return;
    _reading = true;
    try {
      for (final m in followed) {
        final had = Facts.known(m.url);
        final now = await Facts.find(m, age: const Duration(hours: 12));
        if (now != had) notifyListeners();
      }
    } finally {
      _reading = false;
    }
  }

  /// Monday to Sunday of the week of [now].
  List<(DateTime, List<NewEpisode>)> week([DateTime? now]) {
    final at = now ?? DateTime.now();
    final days = [for (var i = 0; i < 7; i++) (DateTime(at.year, at.month, at.day - at.weekday + 1 + i), <NewEpisode>[])];
    for (final m in followed) {
      final f = Facts.known(m.url);
      for (final e in f?.episodes.keys ?? const <String>[]) {
        final on = f!.aired(e)!;
        for (final (day, list) in days) {
          if (on.year == day.year && on.month == day.month && on.day == day.day) {
            list.add((media: m, episode: e, at: on, watched: WatchHistory.shared.watched(m.url, e)));
          }
        }
      }
    }
    return days;
  }

  /// Out within two weeks and not watched, the latest first.
  List<NewEpisode> unseen([DateTime? now]) {
    final at = now ?? DateTime.now();
    return [
      for (final m in followed)
        if (Facts.known(m.url) case final f?)
          for (final e in f.out(at))
            if (at.difference(f.aired(e)!).inDays < 14 && !WatchHistory.shared.watched(m.url, e)) (media: m, episode: e, at: f.aired(e)!, watched: false),
    ]..sort((a, b) => b.at.compareTo(a.at));
  }

  /// What comes after the episode [e] stopped at, when that one was seen to its end and the next is out.
  /// [fresh]: it came out in the last two weeks.
  static ({String episode, bool fresh})? after(WatchEntry e, [DateTime? now]) {
    final f = Facts.known(e.media.url), at = now ?? DateTime.now();
    if (f == null || e.episode.isMovie || !WatchHistory.shared.watched(e.media.url, e.episode.id)) return null;
    final next = f.next(e.episode.id, at);
    return next == null ? null : (episode: next, fresh: at.difference(f.aired(next)!).inDays < 14);
  }

  static String words(String episode) {
    final at = episode.split('-');
    return '${at.first} сезон, ${at.last} серия';
  }
}
