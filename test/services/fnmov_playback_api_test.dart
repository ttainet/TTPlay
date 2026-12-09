import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ttplay/services/fnmov_playback_api.dart';

void main() {
  group('FnMovPlaybackApi.buildAuthx', () {
    test('matches the FnMOV web-client protocol vector', () {
      final authx = FnMovPlaybackApi.buildAuthx(
        body: '{"media_guid":"item-1","ip":"ip","header":{"User-Agent":["TTPlay"]}}',
        nonce: '123456',
        timestamp: '1700000000000',
        path: '/v/api/v1/stream',
      );

      expect(authx, 'nonce=123456&timestamp=1700000000000&sign=1a8929330b78bef59aea7ffc4275105a');
    });
  });

  group('FnMovPlaybackApi.resolveDirectUrl', () {
    test('returns the direct link FnMOV resolves for a .strm item', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'direct_link_qualities': [
                {'url': 'http://media.example/direct.mkv', 'is_m3u8': false},
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final url = await FnMovPlaybackApi.resolveDirectUrl(
        baseUrl: 'http://fnmov.example:8005',
        accessToken: 'token-1',
        itemId: 'item-1',
        client: client,
      );

      expect(url, 'http://media.example/direct.mkv');
      expect(captured.url.toString(), 'http://fnmov.example:8005/v/api/v1/stream');
      expect(captured.headers['Authorization'], 'token-1');
      expect(captured.headers['X-Trim-Client'], 'web');
      expect(captured.headers['X-Trim-Client-Version'], '640');
      expect(captured.headers['authx'], startsWith('nonce='));
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['media_guid'], 'item-1');
      expect(body['header'], {
        'User-Agent': ['TTPlay'],
      });
    });

    test('returns null for an ordinary Jellyfin server', () async {
      final client = MockClient((_) async => http.Response('not found', 404));

      final url = await FnMovPlaybackApi.resolveDirectUrl(
        baseUrl: 'https://jellyfin.example',
        accessToken: 'token-1',
        itemId: 'item-1',
        client: client,
      );

      expect(url, isNull);
    });
  });
}
