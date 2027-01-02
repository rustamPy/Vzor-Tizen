import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'people.dart';
import 'providers/site_provider.dart';
import 'tizen.dart';

/// Small user preferences.
class Settings extends ChangeNotifier {
  Settings._();
  static final shared = Settings._();

  SharedPreferences? _p;

  // Keep one origin per process for the WebView pool, cookies and active screens.
  SiteProvider site = SiteProvider.kinogo;
  SiteProvider nextSite = SiteProvider.kinogo;

  Future<void> setSite(SiteProvider? value) async {
    if (value == null || !await _p!.setString('settings.site', value.id)) return;
    nextSite = value;
    notifyListeners();
  }
  bool autoNext = true;

  /// How the picture sits on the screen (see VideoFit).
  VideoFit videoFit = VideoFit.safe;

  /// The order sections open in.
  SiteSort sectionSort = SiteSort.date;

  /// Jump over the opening titles a player marks (ACDN's "skip intro" marks).
  bool skipInserts = false;

  /// The English voice and subtitles first, where a video has them and no other was picked.
  bool english = true;

  /// The trailer plays behind a title's page. Not by itself on a weak TV: a browser takes much of its memory.
  bool trailer = !Tizen.light;

  /// Computers: the empty bars around the picture glow with its colours (see Glow).
  bool glow = true;

  /// Name shown to friends in a watch-together room. Empty = taken from the account email.
  String nick = '';

  // ---- voice in a room
  /// Microphone device id; empty = the system default.
  String mic = '';
  NoiseMode noise = NoiseMode.strong;

  /// Turn the film down a little while someone speaks.
  bool duck = true;

  /// Start voice as soon as you are in a room, so you can talk while the video loads.
  bool voiceOnJoin = true;

  /// Pause the film when someone talks for more than [talkPauseSecs], go on when everyone is quiet.
  bool talkPause = true;

  /// Android: the picture through the TV's own decoder straight onto the screen, without OpenGL.
  /// Set by itself when mpv could not get a GL context there (the picture stayed black, 19.12).
  bool plainVideo = false;

  /// The quality last picked in the player (its height), kept for the next titles too (asked on
  /// 4pda: it went back to the best each time). Null: the best there is.
  int? quality;

  /// KINOGO on a TV changes its quality by the line's speed; off once the TV could not take a change.
  bool kinotonAuto = true;
  void setKinotonAuto(bool v) {
    if (v == kinotonAuto) return;
    kinotonAuto = v;
    _p?.setBool('settings.kinotonAuto', v);
    notifyListeners();
  }

  /// The AI provider for search: 'pollinations', 'groq', 'gemini', 'openai'.
  String aiProvider = 'pollinations';

  /// API key for the chosen AI provider (empty for Pollinations).
  String aiKey = '';

  /// The model to use for the chosen provider (empty = default for that provider).
  String aiModel = '';

  /// How many AI search calls were made today.
  int aiCallsToday = 0;

  /// The date (yyyy-MM-dd) of the last AI call, to reset the counter each day.
  String aiCallsDate = '';

  static const talkPauseSecs = 5;
  static const quietResumeSecs = 3;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    site = nextSite = SiteProvider.named(_p!.getString('settings.site'));
    autoNext = _p!.getBool('settings.autoNext') ?? true;
    videoFit = VideoFit.values.where((v) => v.name == _p!.getString('settings.videoFit')).firstOrNull ?? VideoFit.safe;
    sectionSort = SiteSort.values.where((v) => v.name == _p!.getString('settings.sectionSort')).firstOrNull ?? SiteSort.date;
    skipInserts = _p!.getBool('settings.skipInserts') ?? false;
    english = _p!.getBool('settings.english') ?? true;
    trailer = _p!.getBool('settings.trailer') ?? !Tizen.light;
    glow = _p!.getBool('settings.glow') ?? true;
    mic = _p!.getString('settings.mic') ?? '';
    noise = NoiseMode.values.where((v) => v.name == _p!.getString('settings.noise')).firstOrNull ?? NoiseMode.strong;
    duck = _p!.getBool('settings.duck') ?? true;
    voiceOnJoin = _p!.getBool('settings.voiceOnJoin') ?? true;
    talkPause = _p!.getBool('settings.talkPause') ?? true;
    plainVideo = _p!.getBool('settings.plainVideo') ?? Tizen.light;
    final q = _p!.getInt('settings.quality') ?? 1080;
    quality = q == 0 ? null : q;
    kinotonAuto = _p!.getBool('settings.kinotonAuto') ?? true;
    aiProvider = _p!.getString('settings.aiProvider') ?? 'pollinations';
    aiKey = _p!.getString('settings.aiKey') ?? '';
    // Clear saved model when it no longer matches the provider's expected format.
    final savedModel = _p!.getString('settings.aiModel') ?? '';
    final validModel = switch (aiProvider) {
      'gemini' => savedModel.startsWith('models/') ? savedModel : '',
      'groq' => savedModel.isNotEmpty && !savedModel.contains('/') ? savedModel : '',
      _ => savedModel,
    };
    aiModel = validModel;
    if (validModel != savedModel) _p?.remove('settings.aiModel');
    aiCallsToday = _p!.getInt('settings.aiCallsToday') ?? 0;
    aiCallsDate = _p!.getString('settings.aiCallsDate') ?? '';
    loadPerson();
  }

  static const nickKey = 'settings.nick', _choicesKey = 'settings.choices';

  /// What is not the device's but the person's who watches (see [People]).
  void loadPerson() {
    nick = _p?.getString(People.key(nickKey)) ?? '';
    try {
      _choices = Map<String, Object?>.from(jsonDecode(_p?.getString(People.key(_choicesKey)) ?? '{}') as Map);
    } catch (_) {
      _choices = {};
    }
    notifyListeners();
  }

  void setMic(String v) {
    mic = v;
    v.isEmpty ? _p?.remove('settings.mic') : _p?.setString('settings.mic', v);
    notifyListeners();
  }

  void setNoise(NoiseMode v) {
    noise = v;
    _p?.setString('settings.noise', v.name);
    notifyListeners();
  }

  void setAi(String provider, String key, {String model = ''}) {
    aiProvider = provider;
    aiKey = key;
    aiModel = model;
    _p?.setString('settings.aiProvider', provider);
    key.isEmpty ? _p?.remove('settings.aiKey') : _p?.setString('settings.aiKey', key);
    model.isEmpty ? _p?.remove('settings.aiModel') : _p?.setString('settings.aiModel', model);
    notifyListeners();
  }

  /// Increments the daily AI call counter, resetting it when the date changes.
  void countAiCall() {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (aiCallsDate != today) {
      aiCallsToday = 0;
      aiCallsDate = today;
      _p?.setString('settings.aiCallsDate', today);
    }
    aiCallsToday++;
    _p?.setInt('settings.aiCallsToday', aiCallsToday);
    notifyListeners();
  }

  void setQuality(int? h) {
    if (h == quality) return;
    quality = h;
    _p?.setInt('settings.quality', h ?? 0); // 0: no wish, unlike never chosen
    notifyListeners();
  }

  void setPlainVideo(bool v) {
    plainVideo = v;
    _p?.setBool('settings.plainVideo', v);
    notifyListeners();
  }

  void setVoiceOnJoin(bool v) {
    voiceOnJoin = v;
    _p?.setBool('settings.voiceOnJoin', v);
    notifyListeners();
  }

  void setDuck(bool v) {
    duck = v;
    _p?.setBool('settings.duck', v);
    notifyListeners();
  }

  void setTalkPause(bool v) {
    talkPause = v;
    _p?.setBool('settings.talkPause', v);
    notifyListeners();
  }

  /// The player and dub last picked for each title (by its page address): opening it again, or the
  /// next episode, plays the same voice. Newest last; the oldest go beyond 300 titles.
  Map<String, Object?> _choices = {};

  ({Provider? provider, String? dub})? choiceFor(String media) {
    final c = _choices[media];
    if (c is! Map) return null;
    return (provider: Provider.values.where((v) => v.name == c['p']).firstOrNull, dub: c['d'] as String?);
  }

  /// The player the title last played with (its saved position is in that player's timeline).
  Provider? lastPlayed(String media) {
    final c = _choices['last:$media'];
    return Provider.values.where((v) => v.name == c).firstOrNull;
  }

  void setLastPlayed(String media, Provider p) {
    if (_choices['last:$media'] == p.name) return;
    _choices.remove('last:$media');
    _choices['last:$media'] = p.name;
    _p?.setString(People.key(_choicesKey), jsonEncode(_choices));
  }

  void setChoice(String media, Provider provider, String? dub) {
    _choices.remove(media);
    _choices[media] = {'p': provider.name, if (dub != null) 'd': dub};
    while (_choices.length > 300) {
      _choices.remove(_choices.keys.first);
    }
    _p?.setString(People.key(_choicesKey), jsonEncode(_choices));
  }

  void setGlow(bool v) {
    glow = v;
    _p?.setBool('settings.glow', v);
    notifyListeners();
  }

  void setTrailer(bool v) {
    trailer = v;
    _p?.setBool('settings.trailer', v);
    notifyListeners();
  }

  void setEnglish(bool v) {
    english = v;
    _p?.setBool('settings.english', v);
    notifyListeners();
  }

  void setSkipInserts(bool v) {
    skipInserts = v;
    _p?.setBool('settings.skipInserts', v);
    notifyListeners();
  }

  void setSectionSort(SiteSort v) {
    sectionSort = v;
    _p?.setString('settings.sectionSort', v.name);
    notifyListeners();
  }

  void setVideoFit(VideoFit v) {
    videoFit = v;
    _p?.setString('settings.videoFit', v.name);
    notifyListeners();
  }

  void setAutoNext(bool v) {
    autoNext = v;
    _p?.setBool('settings.autoNext', v);
    notifyListeners();
  }

  void setNick(String v) {
    nick = v.trim().length > 32 ? v.trim().substring(0, 32) : v.trim();
    nick.isEmpty ? _p?.remove(People.key(nickKey)) : _p?.setString(People.key(nickKey), nick);
    notifyListeners();
  }
}

/// How hard the microphone is cleaned up before it goes to friends.
enum NoiseMode {
  off('Выкл.', 'Микрофон как есть: без обработки шума и без голосовой активации (фильм из колонок тоже слышно)'),
  normal('Обычное', 'Убирает ровный шум: вентилятор, улицу, гул'),
  /// Two small neural networks on top of the normal one: GTCRN for the voice band, RNNoise above it
  /// (kinolet_gtcrn.c): keyboard, street, fan, dishes, with the voice kept clean.
  strong('Нейросеть', 'Убирает клавиатуру, улицу, вентилятор, посуду и не портит голос: как Krisp в Discord');

  const NoiseMode(this.title, this.hint);
  final String title, hint;
}

/// The picture's place on the screen. [safe] (the default) keeps it off the notch and the rounded
/// corners of a phone held sideways (a wide film went under them); [full] without that margin
/// (two fingers then scale the picture to the very edges); [cover] fills it, cutting the sides;
/// [stretch] fills it, out of shape. "16:9" and "4:3" are gone: they forced that shape on any film,
/// a 2.4:1 one looked squeezed (15.12); two fingers scale it instead. The one picked is kept;
/// until then [safe] (the same as [full] where the screen has no notch or rounded corners).
enum VideoFit {
  safe('С отступом'),
  full('Без отступа'),
  cover('Заполнить'),
  stretch('Растянуть');

  const VideoFit(this.title);
  final String title;
}
