import 'package:flutter_test/flutter_test.dart';
import 'package:ttplay/media/media_backend.dart';
import 'package:ttplay/media/media_item.dart';
import 'package:ttplay/media/media_kind.dart';
import 'package:ttplay/media/media_version.dart';
import 'package:ttplay/media/movie_copy_merge.dart';

import '../test_helpers/media_items.dart';

MediaItem _movie(String id, {String? tmdb, String? imdb, List<MediaVersion>? versions}) => testMediaItem(
  id: id,
  backend: MediaBackend.jellyfin,
  kind: MediaKind.movie,
  title: '深度安静',
  year: 2026,
  mediaVersions: versions,
  raw: {
    'ProviderIds': {'Tmdb': ?tmdb, 'Imdb': ?imdb},
  },
);

void main() {
  group('mergeDuplicateMovieCopies', () {
    test('keeps one row and unions versions for copies sharing a TMDB id', () {
      final merged = mergeDuplicateMovieCopies([
        _movie(
          'local',
          tmdb: '1239037',
          versions: const [MediaVersion(id: 'source-a', height: 2160)],
        ),
        _movie(
          'strm',
          tmdb: '1239037',
          versions: const [MediaVersion(id: 'source-b', height: 1080)],
        ),
      ]);

      expect(merged, hasLength(1));
      expect(merged.single.id, 'local');
      expect(merged.single.mediaVersions?.map((version) => version.id), ['source-a', 'source-b']);
    });

    test('deduplicates a version repeated on both rows', () {
      final merged = mergeDuplicateMovieCopies([
        _movie(
          'a',
          imdb: 'tt36354070',
          versions: const [MediaVersion(id: 'same-source')],
        ),
        _movie(
          'b',
          imdb: 'tt36354070',
          versions: const [MediaVersion(id: 'same-source')],
        ),
      ]);

      expect(merged, hasLength(1));
      expect(merged.single.mediaVersions, hasLength(1));
    });

    test('merges transitively when rows bridge TMDB and IMDb ids', () {
      final merged = mergeDuplicateMovieCopies([
        _movie('a', tmdb: '1239037'),
        _movie('b', tmdb: '1239037', imdb: 'tt36354070'),
        _movie('c', imdb: 'tt36354070'),
      ]);

      expect(merged, hasLength(1));
      expect(merged.single.id, 'a');
    });

    test('never merges rows without a strong external id', () {
      final merged = mergeDuplicateMovieCopies([_movie('a'), _movie('b')]);

      expect(merged.map((item) => item.id), ['a', 'b']);
    });

    test('does not merge different external ids', () {
      final merged = mergeDuplicateMovieCopies([_movie('a', tmdb: '1'), _movie('b', tmdb: '2')]);

      expect(merged, hasLength(2));
    });
  });

  test('hasDuplicateMovieCopies detects a repeated external id only', () {
    expect(hasDuplicateMovieCopies([_movie('a', tmdb: '1'), _movie('b', tmdb: '1')]), isTrue);
    expect(hasDuplicateMovieCopies([_movie('a'), _movie('b')]), isFalse);
  });
}
