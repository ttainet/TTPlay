import '../utils/external_ids.dart';
import 'media_item.dart';
import 'media_kind.dart';
import 'media_version.dart';

/// Collapse library rows that describe the same movie into one item with every
/// playable version attached.
///
/// Some MediaBrowser servers (FnMOV is the motivating case) return one row per
/// physical folder for the same movie instead of exposing those files as
/// `MediaSources` on one row. The rows carry the same `ProviderIds`, so the
/// first strong external id is a reliable identity. Rows without an external id
/// are never merged: title/year alone can collide across unrelated films.
///
/// The first row in [items] is the canonical display row, preserving the
/// server's sort order. Version lists are unioned and de-duplicated by
/// `MediaVersion.id`; metadata always comes from the canonical row.
List<MediaItem> mergeDuplicateMovieCopies(Iterable<MediaItem> items) {
  final slots = <Object>[];
  final groups = <_MovieMergeGroup>[];

  for (final item in items) {
    if (item.kind != MediaKind.movie) {
      slots.add(item);
      continue;
    }
    final identities = _movieIdentityKeys(item);
    if (identities.isEmpty) {
      slots.add(item);
      continue;
    }

    final matches = <_MovieMergeGroup>[];
    for (final group in groups) {
      if (group.identities.any(identities.contains)) matches.add(group);
    }

    if (matches.isEmpty) {
      final group = _MovieMergeGroup(item: item, identities: {...identities}, slot: slots.length);
      groups.add(group);
      slots.add(group);
      continue;
    }

    // An item may bridge two earlier groups (one row has Tmdb, another Imdb).
    // Fold every match into the earliest group so one movie always has one
    // canonical row, then drop the absorbed groups.
    final target = matches.first;
    target.copyItems.add(item);
    target.identities.addAll(identities);
    target.clearMerged();
    for (final absorbed in matches.skip(1)) {
      target.copyItems.addAll(absorbed.copyItems);
      target.identities.addAll(absorbed.identities);
      target.clearMerged();
      groups.remove(absorbed);
      slots[absorbed.slot] = const _RemovedMovieCopy();
    }
  }

  return List.unmodifiable([
    for (final slot in slots)
      if (slot is _MovieMergeGroup) slot.merged() else if (slot is MediaItem) slot,
  ]);
}

/// Whether [items] contain at least one group of movie rows sharing a strong
/// external identity. Lets callers avoid the cost of a completeness pass on
/// ordinary libraries.
bool hasDuplicateMovieCopies(Iterable<MediaItem> items) {
  final seen = <String>{};
  for (final item in items) {
    if (item.kind != MediaKind.movie) continue;
    for (final identity in _movieIdentityKeys(item)) {
      if (!seen.add(identity)) return true;
    }
  }
  return false;
}

Set<String> _movieIdentityKeys(MediaItem item) {
  final providerIds = item.raw?['ProviderIds'];
  if (providerIds is! Map) return const {};
  final ids = ExternalIds.fromJellyfinProviderIds(providerIds.map((key, value) => MapEntry(key.toString(), value)));
  return {
    if (ids.imdb != null) 'imdb:${ids.imdb}',
    if (ids.tmdb != null) 'tmdb:${ids.tmdb}',
    if (ids.tvdb != null) 'tvdb:${ids.tvdb}',
  };
}

class _MovieMergeGroup {
  _MovieMergeGroup({required this.item, required this.identities, required this.slot});

  final MediaItem item;
  final int slot;
  final Set<String> identities;
  final List<MediaItem> copyItems = [];
  MediaItem? _cached;

  void clearMerged() => _cached = null;

  MediaItem merged() {
    final cached = _cached;
    if (cached != null) return cached;

    final versions = <MediaVersion>[];
    final seenIds = <String>{};
    for (final copy in [item, ...copyItems]) {
      for (final version in copy.mediaVersions ?? const <MediaVersion>[]) {
        if (seenIds.add(version.id)) versions.add(version);
      }
    }
    final merged = versions.length == (item.mediaVersions?.length ?? 0)
        ? item
        : item.copyWith(mediaVersions: versions.isEmpty ? null : List.unmodifiable(versions));
    _cached = merged;
    return merged;
  }
}

class _RemovedMovieCopy {
  const _RemovedMovieCopy();
}
