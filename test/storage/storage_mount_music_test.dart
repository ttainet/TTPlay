import 'package:flutter_test/flutter_test.dart';
import 'package:ttplay/storage/storage_mount.dart';

void main() {
  group('StorageMount music/video folder isolation', () {
    test('validateFolderOverlap rejects identical and parent/child folders', () {
      expect(
        StorageMount.validateFolderOverlap(['/Movies'], ['/Movies']),
        isNotNull,
      );
      expect(
        StorageMount.validateFolderOverlap(['/Media'], ['/Media/Music']),
        isNotNull,
      );
      expect(
        StorageMount.validateFolderOverlap(['/Media/Movies'], ['/Media']),
        isNotNull,
      );
      expect(
        StorageMount.validateFolderOverlap(['/'], ['/Music']),
        isNotNull,
      );
      expect(
        StorageMount.validateFolderOverlap(['/Movies', '/TV'], ['/Music', '/Podcasts/Lossless']),
        isNull,
      );
    });

    test('dual-scope mount isolates video and music directory traversal & files', () {
      const mount = StorageMount(
        id: 'quark_1',
        kind: StorageKind.quark,
        displayName: 'Quark',
        config: {
          MountKeys.includePaths: ['/电影电视剧'],
          MountKeys.musicIncludePaths: ['/无损音乐'],
          MountKeys.excludePaths: ['/电影电视剧/Temp', '/无损音乐/Sample'],
        },
      );

      expect(mount.hasVideoScope, isTrue);
      expect(mount.hasMusicScope, isTrue);

      expect(mount.canTraverseVideoDirectory('/电影电视剧/电影'), isTrue);
      expect(mount.canTraverseVideoDirectory('/无损音乐/Jay'), isFalse);
      expect(mount.isVideoFileAllowed('/电影电视剧/Avatar.mkv'), isTrue);
      expect(mount.isVideoFileAllowed('/无损音乐/Jay/01.flac'), isFalse);

      expect(mount.canTraverseMusicDirectory('/无损音乐/Jay'), isTrue);
      expect(mount.canTraverseMusicDirectory('/电影电视剧/电影'), isFalse);
      expect(mount.canTraverseMusicDirectory('/无损音乐/Sample'), isFalse);
      expect(mount.isMusicFileAllowed('/无损音乐/Jay/01.flac'), isTrue);
      expect(mount.isMusicFileAllowed('/无损音乐/Sample/01.flac'), isFalse);
      expect(mount.isMusicFileAllowed('/电影电视剧/Avatar.mkv'), isFalse);
    });

    test('music-only cloud mount sets hasVideoScope = false and never traverses root as video', () {
      const mount = StorageMount(
        id: 'webdav_1',
        kind: StorageKind.webdav,
        displayName: 'WebDAV Music',
        config: {
          MountKeys.musicIncludePaths: ['/Music'],
        },
      );

      expect(mount.hasVideoScope, isFalse);
      expect(mount.hasMusicScope, isTrue);
      expect(mount.canTraverseVideoDirectory('/'), isFalse);
      expect(mount.canTraverseVideoDirectory('/Movies'), isFalse);
      expect(mount.isVideoFileAllowed('/Movies/a.mkv'), isFalse);

      expect(mount.canTraverseMusicDirectory('/'), isTrue); // ancestor toward /Music
      expect(mount.canTraverseMusicDirectory('/Music/Artist'), isTrue);
      expect(mount.isMusicFileAllowed('/Music/Artist/song.mp3'), isTrue);
      expect(mount.isMusicFileAllowed('/Other/song.mp3'), isFalse);
    });

    test('local mount respects localContentType = music vs video', () {
      const localMusic = StorageMount(
        id: 'local_music',
        kind: StorageKind.local,
        displayName: 'Local Music',
        config: {
          MountKeys.rootPath: r'D:\Music',
          MountKeys.localContentType: MountContentTypes.music,
        },
      );
      expect(localMusic.localContentType, MountContentTypes.music);
      expect(localMusic.hasMusicScope, isTrue);
      expect(localMusic.hasVideoScope, isFalse);
      expect(localMusic.isMusicFileAllowed('/Jay/01.flac'), isTrue);
      expect(localMusic.isVideoFileAllowed('/Jay/01.mkv'), isFalse);

      const localVideo = StorageMount(
        id: 'local_video',
        kind: StorageKind.local,
        displayName: 'Local Video',
        config: {MountKeys.rootPath: r'D:\Movies'},
      );
      expect(localVideo.localContentType, MountContentTypes.video);
      expect(localVideo.hasVideoScope, isTrue);
      expect(localVideo.hasMusicScope, isFalse);
      expect(localVideo.isMusicFileAllowed('/Jay/01.flac'), isFalse);
    });
  });
}
