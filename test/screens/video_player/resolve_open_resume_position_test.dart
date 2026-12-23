import 'package:flutter_test/flutter_test.dart';
import 'package:ttplay/screens/video_player_screen.dart';

/// Pins the precedence contract of [resolveOpenResumePosition] (#2303):
/// explicit request > shuffle-starts-from-beginning > offline progress >
/// server view offset.
void main() {
  group('resolveOpenResumePosition', () {
    test('explicit request wins over every other source', () {
      expect(
        resolveOpenResumePosition(
          requested: const Duration(minutes: 7),
          shuffleFromBeginning: true,
          offlineOffsetMs: 60_000,
          viewOffsetMs: 120_000,
        ),
        const Duration(minutes: 7),
      );
    });

    test('shuffle override returns zero even with stored offsets', () {
      expect(
        resolveOpenResumePosition(shuffleFromBeginning: true, offlineOffsetMs: 60_000, viewOffsetMs: 120_000),
        Duration.zero,
      );
    });

    test('offline progress beats the server view offset', () {
      expect(resolveOpenResumePosition(offlineOffsetMs: 60_000, viewOffsetMs: 120_000), const Duration(minutes: 1));
    });

    test('falls back to the server view offset', () {
      expect(resolveOpenResumePosition(viewOffsetMs: 120_000), const Duration(minutes: 2));
    });

    test('returns null when nothing is known', () {
      expect(resolveOpenResumePosition(), isNull);
      expect(resolveOpenResumePosition(offlineOffsetMs: 0), isNull);
    });

    test('restarts from zero when stored offset is at or near the end of an episode', () {
      const episodeMs = 45 * 60 * 1000;
      expect(resolveOpenResumePosition(viewOffsetMs: episodeMs, durationMs: episodeMs), Duration.zero);
      expect(
        resolveOpenResumePosition(viewOffsetMs: episodeMs - nearEndResumeMaxTailMs, durationMs: episodeMs),
        Duration.zero,
      );
      expect(resolveOpenResumePosition(viewOffsetMs: episodeMs + 5_000, durationMs: episodeMs), Duration.zero);
    });

    test('keeps normal mid-episode resume offsets outside the tail window', () {
      const episodeMs = 45 * 60 * 1000;
      const offsetMs = episodeMs - 20_000;
      expect(
        resolveOpenResumePosition(viewOffsetMs: offsetMs, durationMs: episodeMs),
        const Duration(milliseconds: offsetMs),
      );
    });

    test('uses proportional 5 percent tail window (1 s floor) for short clips', () {
      // 60 s clip -> 3 s tail window.
      expect(resolveOpenResumePosition(viewOffsetMs: 57_000, durationMs: 60_000), Duration.zero);
      expect(resolveOpenResumePosition(viewOffsetMs: 56_000, durationMs: 60_000), const Duration(milliseconds: 56_000));

      // 10 s clip -> 1 s floor tail window.
      expect(resolveOpenResumePosition(viewOffsetMs: 9_000, durationMs: 10_000), Duration.zero);
      expect(resolveOpenResumePosition(viewOffsetMs: 8_500, durationMs: 10_000), const Duration(milliseconds: 8_500));
    });

    test('near-end offline offset restarts from zero instead of falling back to server viewOffsetMs', () {
      expect(
        resolveOpenResumePosition(offlineOffsetMs: 59_000, viewOffsetMs: 30_000, durationMs: 60_000),
        Duration.zero,
      );
    });

    test('explicit requested offset is clamped behind duration end guard', () {
      expect(
        resolveOpenResumePosition(requested: const Duration(milliseconds: 60_000), durationMs: 60_000),
        const Duration(milliseconds: 60_000 - explicitResumeEndGuardMs),
      );
      expect(
        resolveOpenResumePosition(requested: const Duration(milliseconds: 65_000), durationMs: 60_000),
        const Duration(milliseconds: 60_000 - explicitResumeEndGuardMs),
      );
      expect(
        resolveOpenResumePosition(requested: const Duration(milliseconds: 1_500), durationMs: 1_500),
        Duration.zero,
      );
    });
  });
}
