// Colours from the TMSP Deck canvas (DESIGN/tmsp-deck/project/Phone.dc.html, const T).
import 'package:material_ui/material_ui.dart';

class Tok {
  const Tok._(this.dark, this.bg, this.text, this.dim, this.card, this.tile, this.line, this.track, this.cta, this.ctaInk,
      this.accent, this.green, this.amber);

  final bool dark;
  final Color bg, text, dim, card, tile, line, track, cta, ctaInk, accent, green, amber;

  static const darkTok = Tok._(true, Color(0xFF0E0F17), Color(0xFFEEEEF6), Color(0xA3F5F6FA), Color(0xFF10121C),
      Color(0x12FFFFFF), Color(0x1AFFFFFF), Color(0x1FFFFFFF), Color(0xFFECEAF6), Color(0xFF1B1D2A), Color(0xFFC1B8F5),
      Color(0xFF9BE3BE), Color(0xFFF3C98A));
  static const lightTok = Tok._(false, Color(0xFFF7F6FA), Color(0xFF1B1D2A), Color(0x9E0D0F1A), Color(0xFFFFFFFF),
      Color(0x0D0D0F1A), Color(0x140D0F1A), Color(0x170D0F1A), Color(0xFF2A2C3D), Color(0xFFF7F6FA), Color(0xFF5E50B8),
      Color(0xFF2F8A5E), Color(0xFF9A5B1E));

  static Tok of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? darkTok : lightTok;
}

ThemeData buildTheme(Brightness b) {
  final t = b == Brightness.dark ? Tok.darkTok : Tok.lightTok;
  return ThemeData(
    brightness: b,
    scaffoldBackgroundColor: t.bg,
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF9B8CF2), brightness: b, surface: t.bg),
    textTheme: Typography.material2021(platform: TargetPlatform.android).englishLike.apply(bodyColor: t.text, displayColor: t.text),
    useMaterial3: true,
  );
}

String bytes(num n) {
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  var i = 0;
  var v = n.toDouble();
  while (v >= 1024 && i < u.length - 1) {
    v /= 1024;
    i++;
  }
  return '${i == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(v < 10 ? 1 : 0)} ${u[i]}';
}
