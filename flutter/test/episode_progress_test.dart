// Podcast progress: where an episode was left, how much is left, and when it counts as played.
//
// EpisodeProgress keeps a cache for the whole test file, so each test uses its own episode ids.

import 'package:flutter_test/flutter_test.dart';
import 'package:player/stores.dart';

import 'support/test_env.dart';

const _hour = Duration(hours: 1);

void main() {
  setUpAll(() => setUpTestEnv());

  test('an episode never played has no position and is neither started nor played', () {
    expect(EpisodeProgress.position('new'), isNull);
    expect(EpisodeProgress.isInProgress('new'), isFalse);
    expect(EpisodeProgress.isPlayed('new'), isFalse);
  });

  test('save remembers the position to resume from', () {
    EpisodeProgress.save('resume', const Duration(minutes: 12, seconds: 5), _hour);
    expect(EpisodeProgress.position('resume'), const Duration(minutes: 12, seconds: 5));
    expect(EpisodeProgress.isInProgress('resume'), isTrue);
  });

  test('remaining and fraction are computed from the saved position and duration', () {
    EpisodeProgress.save('half', const Duration(minutes: 30), _hour);
    expect(EpisodeProgress.remaining('half'), const Duration(minutes: 30));
    expect(EpisodeProgress.fraction('half'), 0.5);
  });

  test('saving beyond 97 % of the duration marks the episode as played', () {
    EpisodeProgress.save('almost', const Duration(minutes: 59), _hour);
    expect(EpisodeProgress.isPlayed('almost'), isTrue);
    expect(EpisodeProgress.position('almost'), isNull);
    expect(EpisodeProgress.isInProgress('almost'), isFalse);
  });

  test('saving at exactly 97 % keeps the episode in progress', () {
    EpisodeProgress.save('edge', const Duration(seconds: 97), const Duration(seconds: 100));
    expect(EpisodeProgress.isPlayed('edge'), isFalse);
    expect(EpisodeProgress.isInProgress('edge'), isTrue);
  });

  test('markUnplayed forgets both the played state and the position', () {
    EpisodeProgress.markPlayed('replay');
    EpisodeProgress.markUnplayed('replay');
    expect(EpisodeProgress.isPlayed('replay'), isFalse);
    expect(EpisodeProgress.position('replay'), isNull);
  });

  test('markPlayedMany marks every given episode as played', () {
    EpisodeProgress.markPlayedMany(['many-1', 'many-2']);
    expect(EpisodeProgress.isPlayed('many-1'), isTrue);
    expect(EpisodeProgress.isPlayed('many-2'), isTrue);
  });

  test('progress is written to the preferences so it survives a restart', () {
    EpisodeProgress.save('https://example.com/kept.mp3', const Duration(seconds: 90), const Duration(seconds: 600));
    expect(prefs.getStringList('episode-progress'), contains('https://example.com/kept.mp3\u000190\u0001600'));
  });

  test('every change notifies the screens through progressSignal', () {
    final before = progressSignal.value;
    EpisodeProgress.save('signal', const Duration(seconds: 10), const Duration(seconds: 100));
    expect(progressSignal.value, greaterThan(before));
  });
}
