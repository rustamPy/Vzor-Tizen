/// The English voice and subtitles among the ones a video has. The sites name them each in its own
/// way ("Английские", "Англ. полные", "English", "eng1"), so they are known by their names.
abstract final class English {
  static RegExp _word(String words) => RegExp('(?<![a-zа-яё])(?:$words)(?![a-zа-яё])', caseSensitive: false);

  static final _english = _word(r'английск[а-яё]*|англ|english|eng?');
  static final _original = _word(r'оригинал[а-яё]*|ориг|original|orig');

  /// The original is not English when its name says another language.
  static final _other = _word(r'рус[а-яё]*|rus?|russian|укр[а-яё]*|ukr?|япон[а-яё]*|jpn?|japanese|корей[а-яё]*|kor?|korean');
  static final _at = RegExp(r'^\s*(сша|великобритания|англия|канада|австралия|новая зеландия|ирландия)', caseSensitive: false);

  /// Only a part of the words, or words about the picture: taken when there is nothing better.
  static final _lesser = _word(r'форс[а-яё]*|forced|надпис[а-яё]*|signs|sdh|cc|коммент[а-яё]*|commentary|тифло[а-яё]*|descri[a-z]*');

  static int _best(List<String> names, bool Function(String) fits) {
    final full = names.indexWhere((n) => fits(n) && !_lesser.hasMatch(n));
    return full >= 0 ? full : names.indexWhere(fits);
  }

  /// The English voice's place among [names], -1 when there is none. "Оригинал" is one for a film
  /// made in an English-speaking [country] (as the site lists them, the main one first).
  static int voice(List<String> names, {String country = ''}) {
    final named = _best(names, _english.hasMatch);
    if (named >= 0 || !_at.hasMatch(country)) return named;
    return _best(names, (n) => _original.hasMatch(n) && !_other.hasMatch(n));
  }

  static int subtitles(List<String> names) => _best(names, _english.hasMatch);
}
