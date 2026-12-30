import 'package:flutter_test/flutter_test.dart';
import 'package:ttplay/library/music_name_parser.dart';

void main() {
  group('MusicNameParser', () {
    test('parses Artist/Album (Year)/Track with scoped music prefix', () {
      final parsed = MusicNameParser.parse(
        '/无损音乐/Jay Chou/Fantasy (2001)/01 - 爱在西元前 [FLAC].flac',
        scopedPrefixes: ['/无损音乐'],
      );
      expect(parsed.artist, 'Jay Chou');
      expect(parsed.album, 'Fantasy');
      expect(parsed.year, 2001);
      expect(parsed.trackNumber, 1);
      expect(parsed.title, '爱在西元前');
    });

    test('parses disc subfolder and disc-track prefix', () {
      final parsed = MusicNameParser.parse(
        '/Music/Pink Floyd/The Wall [1979]/CD2/2-06 Comfortably Numb.flac',
        scopedPrefixes: ['/Music'],
      );
      expect(parsed.artist, 'Pink Floyd');
      expect(parsed.album, 'The Wall');
      expect(parsed.year, 1979);
      expect(parsed.discNumber, 2);
      expect(parsed.trackNumber, 6);
      expect(parsed.title, 'Comfortably Numb');
    });

    test('parses flat Artist - Title filename', () {
      final parsed = MusicNameParser.parse('/Music/陈奕迅 - 十年 (320kbps).mp3');
      expect(parsed.artist, '陈奕迅');
      expect(parsed.title, '十年');
    });
  });
}
