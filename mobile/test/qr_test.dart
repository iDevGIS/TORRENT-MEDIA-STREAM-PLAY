// The QR a Remote shows for pairing and invites (people_screen.dart) must be readable: here, that it is a real code of
// the size its text needs, with the three finder squares.
import 'package:flutter_test/flutter_test.dart';
import 'package:qr/qr.dart';

void main() {
  test('a pairing link fits a QR and has its finder patterns', () {
    const uri = 'tmsp://pair?v=1&h=192.168.1.20&p=47295&c=123456&n=Test%20PC&s=agent&m=home&k=AAAAAAAAAAAAAAAAAAAAAA&r=abc&w=wss%3A%2F%2Flink.example';
    final q = QrImage(QrCode(payload: QrPayload.fromString(uri)));
    expect(q.moduleCount, greaterThanOrEqualTo(37));
    for (final (r, c) in [(0, 0), (0, q.moduleCount - 7), (q.moduleCount - 7, 0)]) {
      expect(q.isDark(r, c), isTrue);
      expect(q.isDark(r + 1, c + 1), isFalse);
      expect(q.isDark(r + 3, c + 3), isTrue);
    }
  });
}
