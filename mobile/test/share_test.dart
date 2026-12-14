import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/core/share.dart';

const key = 'AbCdEfGhIjKlMnOpQrSt_-';
const pc = 'https://link.idevgis.com/$key';
const vid = '0123456789abcdef0123456789abcdef01234567';

void main() {
  test('a link is made as the Link page makes it', () {
    expect(shareUrl(pc, vid), '$pc#/$vid');
    expect(shareUrl(pc, vid, track: 3), '$pc#/$vid/3');
    expect(shareUrl(pc, vid, track: 3, t: 75.9), '$pc#/$vid/3/75');
    expect(shareUrl(pc, vid, t: 12), '$pc#/$vid/0/12'); // a second needs a track before it
    expect(shareUrl(pc, vid, track: 2, t: 0), '$pc#/$vid/2'); // the very start: no second
  });

  test('a link is read back, with or without an invite before it', () {
    expect(parseShare(Uri.parse('$pc#/$vid')), const ShareTarget(key, vid));
    expect(parseShare(Uri.parse('$pc#/$vid/3')), const ShareTarget(key, vid, track: 3));
    expect(parseShare(Uri.parse('$pc#/$vid/3/75')), const ShareTarget(key, vid, track: 3, t: 75));
    expect(parseShare(Uri.parse('$pc#i=AAAAAAAAAAAAAAAAAAAAAA/$vid/0/9')), const ShareTarget(key, vid, track: 0, t: 9));
    for (final t in [-1, 0, 5]) {
      for (final s in [-1, 0, 90]) {
        final u = Uri.parse(shareUrl(pc, vid, track: t, t: s));
        expect(parseShare(u), ShareTarget(key, vid, track: s > 0 && t < 0 ? 0 : t, t: s > 0 ? s : -1));
      }
    }
  });

  test('anything else is not a link to a video', () {
    expect(parseShare(Uri.parse(pc)), isNull); // the PC's page
    expect(parseShare(Uri.parse('$pc#i=AAAAAAAAAAAAAAAAAAAAAA')), isNull); // an invite alone
    expect(parseShare(Uri.parse('http://link.idevgis.com/$key#/$vid')), isNull);
    expect(parseShare(Uri.parse('https://link.idevgis.com/short#/$vid')), isNull);
    expect(parseShare(Uri.parse('https://link.idevgis.com/_/app.js#/$vid')), isNull);
    expect(parseShare(Uri.parse('$pc#/$vid/1/2/3')), isNull);
    expect(parseShare(Uri.parse('$pc#/x')), isNull);
  });

  test('the host key of a Link address', () {
    expect(shareKey(pc), key);
    expect(shareKey(''), '');
    expect(shareKey('https://link.idevgis.com/'), '');
    expect(shareKey('https://link.idevgis.com/a/b'), '');
  });
}
