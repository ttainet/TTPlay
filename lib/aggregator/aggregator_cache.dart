import 'dart:convert';
import 'dart:io' show Directory, File, Platform;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../utils/app_logger.dart';
import 'aggregator_models.dart';

/// Disk-backed cache for resolved TVBox repositories and CMS site probe health,
/// completely isolated from the media library database.
class AggregatorCache {
  const AggregatorCache({this._directoryProvider}) : _disabled = false;

  const AggregatorCache.noop() : _directoryProvider = null, _disabled = true;

  static AggregatorCache createDefault() {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return const AggregatorCache.noop();
    }
    return const AggregatorCache();
  }

  final Future<Directory> Function()? _directoryProvider;
  final bool _disabled;

  Future<Directory?> _resolveDir() async {
    if (_disabled) return null;
    try {
      final root = _directoryProvider != null ? await _directoryProvider() : await getApplicationSupportDirectory();
      final dir = Directory(p.join(root.path, 'aggregator_cache'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (e) {
      appLogger.d('AggregatorCache: cache directory unavailable: $e');
      return null;
    }
  }

  String _safeFileName(String prefix, String key) {
    final hash = sha256.convert(utf8.encode(key)).toString().substring(0, 24);
    return '${prefix}_$hash.json';
  }

  Future<AggregatorResolvedRepo?> readRepo({
    required String sourceId,
    required String expectedFingerprint,
  }) async {
    final dir = await _resolveDir();
    if (dir == null) return null;
    final file = File(p.join(dir.path, _safeFileName('repo', sourceId)));
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final repo = AggregatorResolvedRepo.fromJson(Map<String, dynamic>.from(decoded));
      if (repo.sourceId != sourceId || repo.fingerprint != expectedFingerprint) {
        return null;
      }
      return repo;
    } catch (e) {
      appLogger.d('AggregatorCache: failed to read repo $sourceId: $e');
      return null;
    }
  }

  Future<void> writeRepo(AggregatorResolvedRepo repo) async {
    final dir = await _resolveDir();
    if (dir == null) return;
    final file = File(p.join(dir.path, _safeFileName('repo', repo.sourceId)));
    final tmp = File('${file.path}.tmp');
    try {
      await tmp.writeAsString(jsonEncode(repo.toJson()), flush: true);
      if (await file.exists()) await file.delete();
      await tmp.rename(file.path);
    } catch (e) {
      appLogger.d('AggregatorCache: failed to write repo ${repo.sourceId}: $e');
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  Future<void> deleteRepo(String sourceId) async {
    final dir = await _resolveDir();
    if (dir == null) return;
    final file = File(p.join(dir.path, _safeFileName('repo', sourceId)));
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<Map<String, AggregatorSiteHealth>> readSiteHealth() async {
    final dir = await _resolveDir();
    if (dir == null) return const {};
    final file = File(p.join(dir.path, 'site_health_v1.json'));
    if (!await file.exists()) return const {};
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return const {};
      final now = DateTime.now();
      final out = <String, AggregatorSiteHealth>{};
      for (final entry in decoded.entries) {
        if (entry.value is! Map) continue;
        final health = AggregatorSiteHealth.fromJson(Map<String, dynamic>.from(entry.value as Map));
        // Expire stale probe measurements after 12 hours.
        if (now.difference(health.checkedAt) < const Duration(hours: 12)) {
          out['${entry.key}'] = health;
        }
      }
      return out;
    } catch (e) {
      appLogger.d('AggregatorCache: failed to read site health: $e');
      return const {};
    }
  }

  Future<void> writeSiteHealth(Map<String, AggregatorSiteHealth> healthBySiteKey) async {
    final dir = await _resolveDir();
    if (dir == null) return;
    final file = File(p.join(dir.path, 'site_health_v1.json'));
    final tmp = File('${file.path}.tmp');
    try {
      final payload = <String, dynamic>{
        for (final entry in healthBySiteKey.entries) entry.key: entry.value.toJson(),
      };
      await tmp.writeAsString(jsonEncode(payload), flush: true);
      if (await file.exists()) await file.delete();
      await tmp.rename(file.path);
    } catch (e) {
      appLogger.d('AggregatorCache: failed to write site health: $e');
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }
}
