import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../utils/media_server_timeouts.dart';

/// Resolves playback for FnMOV (飞牛影视) `.strm` library items.
///
/// FnMOV does not implement Jellyfin's `/Items/{id}/PlaybackInfo`; for a
/// `.strm` item its `/Videos/{id}/stream` route answers 400 as well. The
/// library is still playable through FnMOV's own web-player API, which
/// returns the resolved direct URL for the item. This is a deliberately
/// narrow compatibility shim: callers only use it for `.strm` sources, and a
/// failure falls back to the normal Jellyfin stream URL.
class FnMovPlaybackApi {
  FnMovPlaybackApi._();

  /// Constants from FnMOV's web client request signature. They are protocol
  /// identifiers published in the server's own web bundle, not user
  /// credentials; the user token still travels in the Authorization header.
  static const _signatureSecret = 'NDzZTVxnRKP8Z0jXg1VAMonaG8akvh';
  static const _signatureApiKey = '16CCEB3D-AB42-077D-36A1-F355324E4237';
  static const _clientVersion = '640';
  static const _endpoint = '/v/api/v1/stream';
  static final _random = Random.secure();

  /// Returns the first direct-play URL FnMOV exposes for [itemId], or null
  /// when this is not an FnMOV server (or the item has no direct link).
  static Future<String?> resolveDirectUrl({
    required String baseUrl,
    required String accessToken,
    required String itemId,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final ownsClient = client == null;
    try {
      final body = jsonEncode({
        'media_guid': itemId,
        'ip': Uuid().v4(),
        'header': {
          'User-Agent': ['TTPlay'],
        },
      });
      final nonce = (100000 + _random.nextInt(900000)).toString();
      final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
      final authx = buildAuthx(body: body, nonce: nonce, timestamp: timestamp, path: _endpoint);
      final response = await httpClient
          .post(
            Uri.parse('$baseUrl$_endpoint'),
            headers: {
              'Authorization': accessToken,
              'Content-Type': 'application/json',
              'authx': authx,
              'X-Trim-Client': 'web',
              'X-Trim-Client-Version': _clientVersion,
            },
            body: body,
          )
          .timeout(MediaServerTimeouts.jellyfinProbe);
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic> || decoded['code'] != 0) return null;
      final data = decoded['data'];
      if (data is! Map<String, dynamic>) return null;
      final qualities = data['direct_link_qualities'];
      if (qualities is! List) return null;
      for (final entry in qualities) {
        if (entry is! Map) continue;
        final url = entry['url'];
        if (url is String && url.trim().isNotEmpty) return url.trim();
      }
      return null;
    } catch (_) {
      // FnMOV is an optional compatibility path. Any transport, signature or
      // response-shape failure must leave normal Jellyfin playback intact.
      return null;
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Builds the `authx` header value. Kept pure for tests so the protocol
  /// vector can be pinned without a live FnMOV server.
  @visibleForTesting
  static String buildAuthx({
    required String body,
    required String nonce,
    required String timestamp,
    required String path,
  }) {
    final bodyHash = md5.convert(utf8.encode(body)).toString();
    final signature = md5
        .convert(utf8.encode('${_signatureSecret}_${path}_${nonce}_${timestamp}_${bodyHash}_$_signatureApiKey'))
        .toString();
    return 'nonce=$nonce&timestamp=$timestamp&sign=$signature';
  }
}
