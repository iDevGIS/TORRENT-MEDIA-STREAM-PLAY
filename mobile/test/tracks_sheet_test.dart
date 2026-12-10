import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/ui/tracks_sheet.dart';

void main() {
  test('a subtitle file names its language at the end', () {
    expect(fileLang('Movie.2024.th.srt'), 'th');
    expect(fileLang('Movie.eng.forced.ass'), 'eng');
    expect(fileLang('Movie_ENG.srt'), 'eng');
    expect(fileLang('Movie.srt'), '');
    expect(fileLang('Movie.1080p.srt'), ''); // not a language
  });

  test('a track is named by its title, else its language, else its number', () {
    final a = trackPick('a2', no: 2, lang: 'tha', codec: 'aac', channels: 6);
    expect(a.name, 'Thai');
    expect(a.sub, 'AAC · 5.1');
    final b = trackPick('a3', no: 3, title: "Director's commentary", lang: 'eng', codec: 'ac3', channels: 2);
    expect(b.name, "Director's commentary");
    expect(b.sub, 'English · AC3 · Stereo');
    expect(trackPick('t1', no: 1).name, 'Track 1');
    expect(trackPick('t4', no: 4, lang: 'eng', forced: true).sub, 'forced');
    expect(langName('tha'), langName('th'));
  });
}
