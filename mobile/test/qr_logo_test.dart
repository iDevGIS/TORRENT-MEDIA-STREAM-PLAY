// The shared QR picture (people_screen.dart qrPng): the app's logo sits in the middle, the rest of the code is whole.
// QR_OUT=<file> also writes the picture, to read it with a real decoder.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/ui/people_screen.dart';

void main() {
  testWidgets('the shared QR has the logo in its middle and its finder squares', (tester) async {
    const uri = 'tmsp://pair?v=1&h=192.168.100.121%2C100.101.102.103&p=47295&c=123456&n=Living%20room%20PC'
        '&s=AAAAAAAAAAAAAAAAAAAAAA&m=BBBBBBBBBBBBBBBBBBBBBB&k=a2tra2tra2tra2tra2tra2s&r=CCCCCCCCCCCCCCCCCCCCCC&w=link.example.com';
    await tester.runAsync(() async {
      final png = await qrPng(uri);
      final out = Platform.environment['QR_OUT'];
      if (out != null) File(out).writeAsBytesSync(png);
      final img = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
      final px = (await img.toByteData())!;
      List<int> at(int x, int y) => [for (var i = 0; i < 3; i++) px.getUint8((y * img.width + x) * 4 + i)];
      var coloured = 0;                                   // the code is grey shades only: colour = the logo
      for (var d = -40; d <= 40; d++) {
        final c = at(360 + d, 360 + d);
        if ((c[2] - c[1]).abs() > 40) coloured++;
      }
      expect(coloured, greaterThan(5));
      expect(at(10, 10), [255, 255, 255]);                // the quiet edge
      expect(at(54, 54)[0], lessThan(60));                // a finder square's corner
    });
  });
}
