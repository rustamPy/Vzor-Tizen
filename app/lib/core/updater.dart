import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:url_launcher/url_launcher.dart';

import 'diag.dart';
import 'net.dart';
import 'tizen.dart';

class Update {
  Update(this.version, this.notes);
  final String version;
  final String notes;
}

/// Looks for a newer release of this app on GitHub.
class Updater extends ChangeNotifier {
  Updater._();
  static final shared = Updater._();

  String current = '';
  Update? available;
  String? dismissed;
  DateTime _lastCheck = DateTime(2000);

  /// Over-the-air code patch (Shorebird): downloaded in the background, applied on restart.
  final _patches = ShorebirdUpdater();
  int? patch;
  bool patchReady = false;
  bool _patching = false;

  /// On a TV no banner lies over the page (the remote is the home screen's own): the mark on the
  /// profile and the line in it tell.
  bool get show => !ours && (available != null && available!.version != dismissed) || (patchReady && dismissed != 'patch');

  /// "2.6.0" or "2.6.0, патч 3".
  String get currentLabel => patch == null ? current : '$current, патч $patch';

  Future<void> _checkPatch() async {
    if (_patching || patchReady || !_patches.isAvailable) return;
    _patching = true;
    try {
      patch ??= (await _patches.readCurrentPatch())?.number;
      var status = await _patches.checkForUpdate();
      if (status == UpdateStatus.outdated) {
        Diag.log('app', 'patch-downloading', {'current': patch});
        await _patches.update();
        status = await _patches.checkForUpdate();
      }
      if (status == UpdateStatus.restartRequired) {
        patchReady = true;
        Diag.log('app', 'patch-ready', {'next': (await _patches.readNextPatch())?.number});
        notifyListeners();
      }
    } catch (e) {
      Diag.log('app', 'patch-failed', {'error': '$e'});
    } finally {
      _patching = false;
    }
  }

  static const _channel = MethodChannel('kinolet/app');

  /// Applies a downloaded patch. Android relaunches by itself; elsewhere the app closes and is opened again.
  Future<bool> restart() async {
    Diag.log('app', 'restart-for-patch');
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('restart');
        return true;
      } catch (_) {}
    }
    return false;
  }

  /// This app's own releases; Kinolet Installer puts them on the TV.
  static bool get ours => Tizen.small || Platform.isMacOS;
  static const releases = 'https://api.github.com/repos/rustamPy/KinoLet-TV/releases/latest';

  /// The last check got no answer: that is not "you have the newest".
  bool failed = false;

  Future<void> _checkOurs(bool force) async {
    if (current.isEmpty) current = (await PackageInfo.fromPlatform()).version;
    notifyListeners();
    if (!force && DateTime.now().difference(_lastCheck).inHours < 1) return;
    _lastCheck = DateTime.now();
    try {
      final r = await Net.get(releases, headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Kinolet'})
          .timeout(const Duration(seconds: 15));
      if (r.status != 200) throw Exception('HTTP ${r.status}');
      available = ourRelease(r.body, current);
      failed = false;
      Diag.log('app', 'update-check', {'current': current, 'latest': available?.version});
    } catch (e) {
      failed = true;
      Diag.log('app', 'update-check-failed', {'error': '$e'});
    }
    notifyListeners();
  }

  /// GitHub's answer about the latest release, when it is newer than [current].
  @visibleForTesting
  static Update? ourRelease(String body, String current) {
    final j = jsonDecode(body) as Map;
    final v = RegExp(r'\d+(\.\d+)+').firstMatch('${j['tag_name']}')?[0];
    if (v == null) throw const FormatException('no version');
    // The first list of the notes is what is new.
    final news = [
      for (final l in '${j['body'] ?? ''}'.split('\n').skipWhile((l) => !l.startsWith('- ')).takeWhile((l) => l.startsWith('- ')))
        l.substring(2).replaceAll('**', '').trim(),
    ];
    return _newer(v, current) ? Update(v, news.join('\n')) : null;
  }

  Future<void> check({bool force = false}) async {
    if (!ours) unawaited(_checkPatch());
    await _checkOurs(force);
  }

  static bool _newer(String a, String b) {
    List<int> p(String s) => s.split('.').map((x) => int.tryParse(x) ?? 0).toList();
    final x = p(a), y = p(b);
    for (var i = 0; i < 3; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d > 0;
    }
    return false;
  }

  /// The page with the release: the installer there puts it on the TV. On a Mac, the new app itself.
  Future<void> install() => launchUrl(
      Uri.parse('https://github.com/rustamPy/KinoLet-TV/releases/latest${Platform.isMacOS ? '/download/Kinolet-for-mac.dmg' : ''}'),
      mode: LaunchMode.externalApplication);

  void dismiss() {
    dismissed = available?.version ?? (patchReady ? 'patch' : null);
    notifyListeners();
  }
}
