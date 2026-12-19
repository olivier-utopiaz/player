// Automatic lyrics search: what is asked to LRCLIB and what is kept.

import 'package:flutter_test/flutter_test.dart';
import 'package:player/lyrics.dart';

void main() {
  List<LyricsQuery> queries(String title, String artist, String album, {bool hasDuration = true}) =>
      LyricsFinder.queries(title: title, artist: artist, album: album, hasDuration: hasDuration);
  LyricsQuery query(String artist, String album, String title, {bool guess = false}) =>
      (artist: artist, album: album, title: title, guess: guess);

  group('Questions asked to LRCLIB', () {
    test('names are asked as they are first', () {
      expect(queries('Song', 'Artist', 'Album').first, query('Artist', 'Album', 'Song'));
    });

    test('the known artist is removed from the title', () {
      expect(queries('artist - Song', 'Artist', 'Album', hasDuration: false), [query('Artist', 'Album', 'Song')]);
    });

    test('the artist is read from the album folder', () {
      expect(queries('Song', '', 'Artist - Album'), contains(query('Artist', 'Album', 'Song', guess: true)));
      expect(queries('Artist - Song', 'Music', 'Artist - Album'), contains(query('Artist', 'Album', 'Song', guess: true)));
    });

    test('a year or a version is not an artist', () {
      expect(queries('Song', 'Artist', '1994 - Album').any((q) => q.artist == '1994'), isFalse);
      expect(queries('Song - Live', 'Artist', 'Album').any((q) => q.artist == 'Song'), isFalse);
      expect(queries('Artist - 2014 Remaster', 'Artist', 'Album').first, query('Artist', 'Album', 'Artist - 2014 Remaster'));
      expect(queries('Oasis - Live Forever', 'Rock', 'Best of'), contains(query('Oasis', 'Best of', 'Live Forever', guess: true)));
    });

    test('compilations and albums in a genre folder are covered', () {
      expect(queries('Artist - Song', 'Electro', 'Best of'), contains(query('Artist', 'Best of', 'Song', guess: true)));
      expect(queries('Song', 'Electro', 'Album'), contains(query('', 'Album', 'Song', guess: true)));
    });

    test('no guess without the duration', () {
      expect(queries('Other - Song', 'Electro', 'Artist - Album', hasDuration: false),
          [query('Electro', 'Artist - Album', 'Other - Song')]);
    });
  });

  test('accents in two pieces are joined', () {
    expect(LyricsFinder.clean('La cabane du pe\u0302cheur'), 'La cabane du p\u00eacheur');
    expect(LyricsFinder.clean(' 夜 🎵 '), '夜 🎵');
  });

  test('"nothing found" is kept a week, unless retried or found by an older search', () {
    final now = DateTime(2026, 12, 19);
    Map<String, dynamic> nothing(int days, {int? search = LrcLib.searchVersion}) =>
        {'instrumental': false, 'date': now.subtract(Duration(days: days)).toIso8601String(), 'search': search};
    expect(LrcLib.isUsable(nothing(1), retry: false, now: now), isTrue);
    expect(LrcLib.isUsable(nothing(1), retry: true, now: now), isFalse);
    expect(LrcLib.isUsable(nothing(8), retry: false, now: now), isFalse);
    expect(LrcLib.isUsable(nothing(1, search: null), retry: false, now: now), isFalse);
    expect(LrcLib.isUsable({'synced': '[00:01.00] La'}, retry: true, now: now), isTrue);
  });
}
