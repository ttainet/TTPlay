import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../session/app_session_models.dart';
import 'scraper_http.dart';
import 'server_metadata_provider.dart';

class ServerMusicConfig {
  const ServerMusicConfig({
    this.itunesEnabled = true,
    this.deezerEnabled = true,
    this.musicbrainzEnabled = true,
    this.lrclibEnabled = true,
    this.enabledProviders = const [],
    this.artworkProxyPath = ServerMetadataProvider.defaultArtworkProxyPath,
    this.proxyImages = false,
  });

  final bool itunesEnabled;
  final bool deezerEnabled;
  final bool musicbrainzEnabled;
  final bool lrclibEnabled;
  final List<String> enabledProviders;
  final String artworkProxyPath;
  final bool proxyImages;

  factory ServerMusicConfig.fromJson(Map<dynamic, dynamic> json) {
    final rawProviders = json['enabled_providers'];
    return ServerMusicConfig(
      itunesEnabled: json['itunes_enabled'] != false,
      deezerEnabled: json['deezer_enabled'] != false,
      musicbrainzEnabled: json['musicbrainz_enabled'] != false,
      lrclibEnabled: json['lrclib_enabled'] != false,
      enabledProviders: [
        if (rawProviders is List)
          for (final p in rawProviders)
            if ('$p'.trim().isNotEmpty) '$p'.trim(),
      ],
      artworkProxyPath: json.str('artwork_proxy_path') ?? ServerMetadataProvider.defaultArtworkProxyPath,
      proxyImages: json['proxy_images'] == true,
    );
  }
}

class MusicSearchCandidate {
  const MusicSearchCandidate({
    required this.source,
    required this.kind,
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.albumId,
    this.artistId,
    this.year,
    this.trackCount,
    this.durationMs,
    this.coverUrl,
    this.albumType,
  });

  final String source;
  final String kind; // artist | album | track
  final String id;
  final String title;
  final String? artist;
  final String? album;
  final String? albumId;
  final String? artistId;
  final int? year;
  final int? trackCount;
  final int? durationMs;
  final String? coverUrl;
  final String? albumType;

  factory MusicSearchCandidate.fromJson(Map<dynamic, dynamic> json) {
    return MusicSearchCandidate(
      source: json.str('source') ?? '',
      kind: json.str('kind') ?? 'album',
      id: json.str('id') ?? '',
      title: json.str('title') ?? '',
      artist: json.str('artist'),
      album: json.str('album'),
      albumId: json.str('album_id'),
      artistId: json.str('artist_id'),
      year: json.integer('year'),
      trackCount: json.integer('track_count'),
      durationMs: json.integer('duration_ms'),
      coverUrl: json.str('cover_url'),
      albumType: json.str('album_type'),
    );
  }
}

class MusicArtistDetail {
  const MusicArtistDetail({
    required this.provider,
    required this.externalId,
    required this.artistKey,
    required this.name,
    this.imageUrl,
    this.backdropUrl,
    this.logoUrl,
    this.bio,
    this.genres = const [],
    this.country,
    this.mbid,
    this.itunesId,
    this.deezerId,
  });

  final String provider;
  final String externalId;
  final String artistKey;
  final String name;
  final String? imageUrl;
  final String? backdropUrl;
  final String? logoUrl;
  final String? bio;
  final List<String> genres;
  final String? country;
  final String? mbid;
  final String? itunesId;
  final String? deezerId;

  factory MusicArtistDetail.fromJson(Map<dynamic, dynamic> json) {
    final rawGenres = json['genres'];
    return MusicArtistDetail(
      provider: json.str('provider') ?? '',
      externalId: json.str('external_id') ?? '',
      artistKey: json.str('artist_key') ?? '',
      name: json.str('name') ?? '',
      imageUrl: json.str('image_url'),
      backdropUrl: json.str('backdrop_url'),
      logoUrl: json.str('logo_url'),
      bio: json.str('bio'),
      genres: [
        if (rawGenres is List)
          for (final g in rawGenres)
            if ('$g'.trim().isNotEmpty) '$g'.trim(),
      ],
      country: json.str('country'),
      mbid: json.str('mbid'),
      itunesId: json.str('itunes_id'),
      deezerId: json.str('deezer_id'),
    );
  }
}

class MusicTrackMeta {
  const MusicTrackMeta({
    required this.number,
    required this.discNumber,
    required this.title,
    this.artist,
    this.durationMs,
    this.isrc,
    this.mbid,
    this.externalId,
  });

  final int number;
  final int discNumber;
  final String title;
  final String? artist;
  final int? durationMs;
  final String? isrc;
  final String? mbid;
  final String? externalId;

  factory MusicTrackMeta.fromJson(Map<dynamic, dynamic> json) {
    return MusicTrackMeta(
      number: json.integer('number') ?? 0,
      discNumber: json.integer('disc_number') ?? 1,
      title: json.str('title') ?? '',
      artist: json.str('artist'),
      durationMs: json.integer('duration_ms'),
      isrc: json.str('isrc'),
      mbid: json.str('mbid'),
      externalId: json.str('external_id'),
    );
  }
}

class MusicAlbumDetail {
  const MusicAlbumDetail({
    required this.provider,
    required this.externalId,
    required this.albumKey,
    required this.title,
    this.artistName,
    this.artistId,
    this.artistKey,
    this.albumType,
    this.year,
    this.releaseDate,
    this.genres = const [],
    this.coverUrl,
    this.trackCount,
    this.discCount,
    this.mbid,
    this.itunesId,
    this.deezerId,
    this.tracks = const [],
  });

  final String provider;
  final String externalId;
  final String albumKey;
  final String title;
  final String? artistName;
  final String? artistId;
  final String? artistKey;
  final String? albumType;
  final int? year;
  final String? releaseDate;
  final List<String> genres;
  final String? coverUrl;
  final int? trackCount;
  final int? discCount;
  final String? mbid;
  final String? itunesId;
  final String? deezerId;
  final List<MusicTrackMeta> tracks;

  factory MusicAlbumDetail.fromJson(Map<dynamic, dynamic> json) {
    final rawGenres = json['genres'];
    return MusicAlbumDetail(
      provider: json.str('provider') ?? '',
      externalId: json.str('external_id') ?? '',
      albumKey: json.str('album_key') ?? '',
      title: json.str('title') ?? '',
      artistName: json.str('artist_name'),
      artistId: json.str('artist_id'),
      artistKey: json.str('artist_key'),
      albumType: json.str('album_type'),
      year: json.integer('year'),
      releaseDate: json.str('release_date'),
      genres: [
        if (rawGenres is List)
          for (final g in rawGenres)
            if ('$g'.trim().isNotEmpty) '$g'.trim(),
      ],
      coverUrl: json.str('cover_url'),
      trackCount: json.integer('track_count'),
      discCount: json.integer('disc_count'),
      mbid: json.str('mbid'),
      itunesId: json.str('itunes_id'),
      deezerId: json.str('deezer_id'),
      tracks: [for (final t in json.objs('tracks')) MusicTrackMeta.fromJson(t)],
    );
  }
}

class MusicIdentifyResult {
  const MusicIdentifyResult({
    required this.matched,
    this.confidence = 0,
    this.source = '',
    this.albumKey,
    this.artistKey,
    this.album,
    this.artist,
    this.track,
  });

  final bool matched;
  final double confidence;
  final String source;
  final String? albumKey;
  final String? artistKey;
  final MusicAlbumDetail? album;
  final MusicArtistDetail? artist;
  final MusicTrackMeta? track;

  factory MusicIdentifyResult.fromJson(Map<dynamic, dynamic> json) {
    final albumObj = json.obj('album');
    final artistObj = json.obj('artist');
    final trackObj = json.obj('track');
    return MusicIdentifyResult(
      matched: json['matched'] == true,
      confidence: json.number('confidence') ?? 0,
      source: json.str('source') ?? '',
      albumKey: json.str('album_key'),
      artistKey: json.str('artist_key'),
      album: albumObj == null ? null : MusicAlbumDetail.fromJson(albumObj),
      artist: artistObj == null ? null : MusicArtistDetail.fromJson(artistObj),
      track: trackObj == null ? null : MusicTrackMeta.fromJson(trackObj),
    );
  }
}

class MusicLyricsResult {
  const MusicLyricsResult({
    required this.found,
    this.provider,
    this.synced = false,
    this.lrcText,
    this.plainText,
  });

  final bool found;
  final String? provider;
  final bool synced;
  final String? lrcText;
  final String? plainText;

  factory MusicLyricsResult.fromJson(Map<dynamic, dynamic> json) {
    return MusicLyricsResult(
      found: json['found'] == true,
      provider: json.str('provider'),
      synced: json['synced'] == true,
      lrcText: json.str('lrc_text'),
      plainText: json.str('plain_text'),
    );
  }
}

class MusicBatchResult {
  const MusicBatchResult({
    required this.artists,
    required this.albums,
    required this.errors,
  });

  final Map<String, MusicArtistDetail> artists;
  final Map<String, MusicAlbumDetail> albums;
  final Map<String, String> errors;
}

class ServerMusicMetadataProvider {
  ServerMusicMetadataProvider({
    required String serverUrl,
    this.language = 'zh-CN',
    this.accessToken,
    HttpClient? client,
  }) : _baseUrl = SelfHostedSession.normalizeServerUrl(serverUrl),
       _client = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 15)),
       _ownsClient = client == null;

  final String _baseUrl;
  final String language;
  final String? accessToken;
  final HttpClient _client;
  final bool _ownsClient;

  bool get _useAuthenticatedEndpoints => (accessToken?.trim().isNotEmpty ?? false);
  String get _prefix => _useAuthenticatedEndpoints ? '/api/v1/music' : '/api/v1/public/music';

  void close() {
    if (_ownsClient) _client.close(force: true);
  }

  static String? resolveMusicArtworkUrl(
    String? raw, {
    required String serverBaseUrl,
    bool proxyImages = false,
    String artworkProxyPath = ServerMetadataProvider.defaultArtworkProxyPath,
    String? workKey,
    String type = 'poster',
  }) {
    final trimmed = raw?.trim() ?? '';
    final base = serverBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) {
      if (base.isNotEmpty && workKey != null && workKey.isNotEmpty) {
        return '$base$artworkProxyPath?work_key=${Uri.encodeQueryComponent(workKey)}&type=${Uri.encodeQueryComponent(type)}';
      }
      return null;
    }
    if (proxyImages && base.isNotEmpty) {
      if (workKey != null && workKey.isNotEmpty) {
        return '$base$artworkProxyPath?work_key=${Uri.encodeQueryComponent(workKey)}&type=${Uri.encodeQueryComponent(type)}';
      }
      return '$base$artworkProxyPath?src=${Uri.encodeQueryComponent(trimmed)}';
    }
    return trimmed;
  }

  Future<ServerMusicConfig> fetchConfig() async {
    final decoded = await _requestJson('GET', '$_prefix/config');
    if (decoded is! Map) throw const ServerMetadataException('Invalid music config response');
    return ServerMusicConfig.fromJson(decoded);
  }

  Future<List<MusicSearchCandidate>> search({
    required String query,
    String kind = 'album',
    String provider = 'all',
    String? artist,
    bool refresh = false,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final params = <String, String>{
      'q': q,
      'kind': kind,
      'provider': provider,
      'lang': language,
      if (artist != null && artist.trim().isNotEmpty) 'artist': artist.trim(),
      if (refresh) 'refresh': '1',
    };
    final decoded = await _requestJson('GET', '$_prefix/search', query: params);
    if (decoded is! Map) return const [];
    return [for (final item in decoded.objs('results')) MusicSearchCandidate.fromJson(item)];
  }

  Future<MusicIdentifyResult> identifyAlbum({
    required String album,
    String? artist,
    int? year,
    int? trackCount,
    String? mbid,
    List<({String title, int discNumber, int trackNumber, int? durationMs, String? isrc, String? mbid})> tracks = const [],
    bool refresh = false,
  }) async {
    final body = <String, Object?>{
      'album': album,
      if (artist != null && artist.isNotEmpty) 'artist': artist,
      if (year != null && year > 0) 'year': year,
      if (trackCount != null && trackCount > 0) 'track_count': trackCount,
      if (mbid != null && mbid.isNotEmpty) 'mbid': mbid,
      if (tracks.isNotEmpty)
        'tracks': [
          for (final t in tracks)
            {
              'title': t.title,
              'disc_number': t.discNumber,
              'track_number': t.trackNumber,
              if (t.durationMs != null && t.durationMs! > 0) 'duration_ms': t.durationMs,
              if (t.isrc != null && t.isrc!.isNotEmpty) 'isrc': t.isrc,
              if (t.mbid != null && t.mbid!.isNotEmpty) 'mbid': t.mbid,
            },
        ],
      'lang': language,
      if (refresh) 'refresh': true,
    };
    final decoded = await _requestJson('POST', '$_prefix/identify-album', body: body);
    if (decoded is! Map) return const MusicIdentifyResult(matched: false);
    return MusicIdentifyResult.fromJson(decoded);
  }

  Future<MusicIdentifyResult> identifyTrack({
    required String title,
    String? artist,
    String? album,
    int? durationMs,
    String? isrc,
    String? mbid,
    bool refresh = false,
  }) async {
    final body = <String, Object?>{
      'title': title,
      if (artist != null && artist.isNotEmpty) 'artist': artist,
      if (album != null && album.isNotEmpty) 'album': album,
      if (durationMs != null && durationMs > 0) 'duration_ms': durationMs,
      if (isrc != null && isrc.isNotEmpty) 'isrc': isrc,
      if (mbid != null && mbid.isNotEmpty) 'mbid': mbid,
      'lang': language,
      if (refresh) 'refresh': true,
    };
    final decoded = await _requestJson('POST', '$_prefix/identify-track', body: body);
    if (decoded is! Map) return const MusicIdentifyResult(matched: false);
    return MusicIdentifyResult.fromJson(decoded);
  }

  Future<MusicArtistDetail?> getArtist(String provider, String id, {bool refresh = false}) async {
    final decoded = await _requestJson(
      'GET',
      '$_prefix/artist/${Uri.encodeComponent(provider)}/${Uri.encodeComponent(id)}',
      query: {'lang': language, if (refresh) 'refresh': '1'},
    );
    if (decoded is! Map) return null;
    final obj = decoded.obj('artist');
    return obj == null ? null : MusicArtistDetail.fromJson(obj);
  }

  Future<MusicAlbumDetail?> getAlbum(String provider, String id, {bool refresh = false}) async {
    final decoded = await _requestJson(
      'GET',
      '$_prefix/album/${Uri.encodeComponent(provider)}/${Uri.encodeComponent(id)}',
      query: {'lang': language, if (refresh) 'refresh': '1'},
    );
    if (decoded is! Map) return null;
    final obj = decoded.obj('album');
    return obj == null ? null : MusicAlbumDetail.fromJson(obj);
  }

  Future<MusicBatchResult> batch({
    List<({String provider, String id})> artists = const [],
    List<({String provider, String id})> albums = const [],
    bool refresh = false,
  }) async {
    if (artists.isEmpty && albums.isEmpty) {
      return const MusicBatchResult(artists: {}, albums: {}, errors: {});
    }
    final decoded = await _requestJson(
      'POST',
      '$_prefix/batch',
      body: {
        'lang': language,
        if (refresh) 'refresh': true,
        if (artists.isNotEmpty) 'artists': [for (final a in artists) {'provider': a.provider, 'id': a.id}],
        if (albums.isNotEmpty) 'albums': [for (final a in albums) {'provider': a.provider, 'id': a.id}],
      },
    );
    if (decoded is! Map) {
      return const MusicBatchResult(artists: {}, albums: {}, errors: {});
    }
    final outArtists = <String, MusicArtistDetail>{};
    final outAlbums = <String, MusicAlbumDetail>{};
    final outErrors = <String, String>{};
    decoded.obj('artists')?.forEach((k, v) {
      if (v is Map) outArtists['$k'] = MusicArtistDetail.fromJson(v);
    });
    decoded.obj('albums')?.forEach((k, v) {
      if (v is Map) outAlbums['$k'] = MusicAlbumDetail.fromJson(v);
    });
    decoded.obj('errors')?.forEach((k, v) {
      outErrors['$k'] = '$v';
    });
    return MusicBatchResult(artists: outArtists, albums: outAlbums, errors: outErrors);
  }

  Future<MusicLyricsResult> getLyrics({
    required String artist,
    required String title,
    String? album,
    int? durationSec,
    bool refresh = false,
  }) async {
    final decoded = await _requestJson(
      'GET',
      '$_prefix/lyrics',
      query: {
        'artist': artist,
        'title': title,
        if (album != null && album.isNotEmpty) 'album': album,
        if (durationSec != null && durationSec > 0) 'duration': '$durationSec',
        if (refresh) 'refresh': '1',
      },
    );
    if (decoded is! Map) return const MusicLyricsResult(found: false);
    return MusicLyricsResult.fromJson(decoded);
  }

  Future<Object?> _requestJson(String method, String path, {Map<String, String>? query, Object? body}) async {
    if (_baseUrl.isEmpty) {
      throw const ServerMetadataException('Metadata server URL is empty', isConfiguration: true);
    }
    final uri = Uri.parse('$_baseUrl$path').replace(queryParameters: (query == null || query.isEmpty) ? null : query);
    final int status;
    final String text;
    try {
      final request = await _client.openUrl(method, uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final tok = accessToken?.trim() ?? '';
      if (tok.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $tok');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final response = await request.close().timeout(const Duration(seconds: 30));
      status = response.statusCode;
      text = await utf8.decodeStream(response).timeout(const Duration(seconds: 30));
    } on TimeoutException catch (e) {
      throw ServerMetadataException('Music metadata server did not answer in time', cause: e);
    } on IOException catch (e) {
      throw ServerMetadataException('Cannot reach ${uri.host}', cause: e);
    }

    if (status == HttpStatus.notFound) return null;

    Object? decoded;
    if (text.isNotEmpty) {
      try {
        decoded = jsonDecode(text);
      } on FormatException catch (e) {
        if (status >= 400) {
          throw ServerMetadataException('Music metadata server answered HTTP $status', statusCode: status, cause: e);
        }
        throw ServerMetadataException('Music metadata server sent an unreadable answer', cause: e);
      }
    }

    if (status >= 400) {
      final msg = decoded is Map
          ? (decoded.str('error') ?? decoded.str('message') ?? 'Music metadata error HTTP $status')
          : 'Music metadata error HTTP $status';
      throw ServerMetadataException(
        msg,
        statusCode: status,
        isConfiguration: status == HttpStatus.unauthorized || status == HttpStatus.forbidden,
      );
    }
    return decoded;
  }
}
