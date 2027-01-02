import 'package:flutter_test/flutter_test.dart';
import 'package:kinolet/core/english.dart';

void main() {
  test('the English voice is known by every name the sites give it', () {
    for (final n in ['Английский', 'англ.', 'Англ. оригинал', 'English', '(English) Original', 'ENG', 'eng1', 'en', 'Дорожка · en-US', 'Original (Eng)']) {
      expect(English.voice(['Дубляж', n]), 1, reason: n);
    }
    for (final n in ['Дубляж', 'Бенгальский (Bengali)', 'Engine Studio', 'LostFilm', 'Рен ТВ', 'Венгерский', 'Русский']) {
      expect(English.voice([n]), -1, reason: n);
    }
  });

  test('"Оригинал" is English only where the film is', () {
    const names = ['Дубляж', 'Оригинал'];
    expect(English.voice(names, country: 'США, Германия'), 1);
    expect(English.voice(names, country: 'Корея Южная'), -1);
    expect(English.voice(names), -1);
    expect(English.voice(['Дубляж', 'Рус. Оригинальный'], country: 'США'), -1);
    expect(English.voice(['Оригинал', 'Английский'], country: 'США'), 1);
  });

  test('English subtitles: the full ones before signs only and a commentary', () {
    expect(English.subtitles(['Русские', 'Английские']), 1);
    expect(English.subtitles(['Рус. полные', 'Англ. форсированные', 'Англ. полные']), 2);
    expect(English.subtitles(['English (Forced)', 'English 2']), 1);
    expect(English.subtitles(['Русские', 'English SDH']), 1);
    expect(English.subtitles(['Русские', 'Украинские']), -1);
    expect(English.subtitles([]), -1);
  });
}
