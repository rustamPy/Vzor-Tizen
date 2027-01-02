import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'diag.dart';
import 'library.dart';
import 'new_episodes.dart';
import 'profile.dart';
import 'settings.dart';

/// Those who watch on this device. Each has their own list, history, suggestions, nick, picture and
/// sign-in, so one account's cloud never gets another person's films. Downloads and the settings of
/// the device itself are everyone's.
///
/// The first one's id is empty: their data stays where it was before there were several.
class People extends ChangeNotifier {
  People._();
  static final shared = People._();

  static const most = 6;
  static const _listKey = 'people.list', _nowKey = 'people.now';

  SharedPreferences? _p;
  List<String> ids = [''];
  String now = '';

  /// Grows with every change of person: what was asked for the one before must not land here.
  int turn = 0;

  /// Nobody has said yet who watches: asked at launch when there are several.
  bool asking = false;

  /// Before everything that reads a person's data.
  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    ids = ['', ...(_p!.getStringList(_listKey) ?? const <String>[]).where((id) => id.isNotEmpty)];
    final last = _p!.getString(_nowKey) ?? '';
    now = ids.contains(last) ? last : '';
    asking = ids.length > 1;
  }

  /// Where the setting [name] of [id] (the one watching now) is kept.
  static String key(String name, [String? id]) => switch (id ?? shared.now) {
        '' => name,
        final p => 'person.$p.$name',
      };

  /// The folder of [id]'s list, history and sign-in.
  static Directory dir([String? id]) => switch (id ?? shared.now) {
        '' => DiskStore.dir,
        final p => Directory('${DiskStore.dir.path}/people/$p')..createSync(recursive: true),
      };

  /// How [id] looks, without becoming them.
  ({String nick, String avatar, String uid}) look(String id) {
    var uid = '';
    try {
      final f = File('${dir(id).path}/${Account.sessionName}');
      if (f.existsSync()) uid = '${(jsonDecode(f.readAsStringSync()) as Map)['userID'] ?? ''}';
    } catch (_) {}
    return (
      nick: _p?.getString(key(Settings.nickKey, id)) ?? '',
      avatar: _p?.getString(key(Profile.avatarKey, id)) ?? '',
      uid: uid,
    );
  }

  /// A new person with a name and a picture to start with; not the one watching yet.
  Future<String> add() async {
    _p ??= await SharedPreferences.getInstance();
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final names = {for (final x in ids) look(x).nick};
    var n = ids.length + 1;
    while (names.contains('Зритель $n')) {
      n++;
    }
    await _p!.setString(key(Settings.nickKey, id), 'Зритель $n');
    await _p!.setString(key(Profile.avatarKey, id), 'p:${n * 3}:${n * 5}');
    ids = [...ids, id];
    await _p!.setStringList(_listKey, ids.sublist(1));
    Diag.log('app', 'person-added', {'people': ids.length});
    notifyListeners();
    return id;
  }

  /// [id] watches from now on. No waiting inside: nothing may come between the one and the other.
  void use(String id) {
    if (!ids.contains(id)) return;
    asking = false;
    if (id != now) {
      WatchHistory.shared.save(share: false);
      turn++;
      now = id;
      _p?.setString(_nowKey, id);
      Settings.shared.loadPerson();
      Tombstones.load();
      WatchHistory.shared.load();
      Library.shared.load();
      NewEpisodes.shared.forget();
      Account.shared.loadPerson();
      Profile.shared.loadPerson();
      Diag.log('app', 'person', {'at': ids.indexOf(id)});
    }
    notifyListeners();
  }

  /// Takes [id] away with everything of theirs on this device. The first one stays always.
  Future<void> remove(String id) async {
    if (id.isEmpty || !ids.contains(id)) return;
    if (id == now) use('');
    ids = [for (final x in ids) if (x != id) x];
    await _p?.setStringList(_listKey, ids.sublist(1));
    for (final k in (_p?.getKeys() ?? const <String>{}).where((k) => k.startsWith('person.$id.')).toList()) {
      await _p?.remove(k);
    }
    try {
      dir(id).deleteSync(recursive: true);
    } catch (e) {
      Diag.log('app', 'person-not-deleted', {'error': '$e'});
    }
    notifyListeners();
  }

  /// Another server: the sign-ins of those not watching now belong to the old one too.
  void signOutOthers() {
    for (final id in ids.where((id) => id != now)) {
      final f = File('${dir(id).path}/${Account.sessionName}');
      if (f.existsSync()) f.deleteSync();
    }
  }
}
