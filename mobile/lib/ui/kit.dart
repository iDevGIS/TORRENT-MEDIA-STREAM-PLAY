// The design's building blocks (DESIGN/tmsp-deck/project/Phone.dc.html): colours (const T), the gradient, the three
// fonts, the stroke icons (const I), the drawn posters (Poster.dc.html + const ART), glass cards, chips, sheets, toasts.
// Every screen is made of these, so a change in the canvas lands here once.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

// -- colours ---------------------------------------------------------------------------------------------------------
class Tok {
  const Tok({
    required this.dark,
    required this.bg,
    required this.text,
    required this.dim,
    required this.glass,
    required this.card,
    required this.cardSolid,
    required this.tile,
    required this.line,
    required this.track,
    required this.sheet,
    required this.tabBg,
    required this.toastBg,
    required this.chipOn,
    required this.chipOnInk,
    required this.cta,
    required this.ctaInk,
    required this.heroShade,
    required this.ambient,
    required this.blobA,
    required this.blobB,
    required this.blobC,
    required this.accentInk,
    required this.green,
    required this.greenInk,
    required this.amber,
    required this.amberInk,
  });

  final bool dark;
  final Color bg, text, dim, glass, card, cardSolid, tile, line, track, sheet, tabBg, toastBg, chipOn, chipOnInk, cta, ctaInk;
  final Color heroShade, blobA, blobB, blobC, accentInk, green, greenInk, amber, amberInk;
  final double ambient;

  // the names the old screens used
  Color get accent => accentInk;

  static const darkTok = Tok(
    dark: true,
    bg: Color(0xFF0E0F17),
    text: Color(0xFFEEEEF6),
    dim: Color(0xA3F5F6FA),
    glass: Color(0x0FFFFFFF),
    card: Color(0xE610121C),
    cardSolid: Color(0xFF10121C),
    tile: Color(0x12FFFFFF),
    line: Color(0x1AFFFFFF),
    track: Color(0x1FFFFFFF),
    sheet: Color(0xE612141E),
    tabBg: Color(0xB812141E),
    toastBg: Color(0xE0181A26),
    chipOn: Color(0xFFECEAF6),
    chipOnInk: Color(0xFF1B1D2A),
    cta: Color(0xFFECEAF6),
    ctaInk: Color(0xFF1B1D2A),
    heroShade: Color(0x800E0F17),
    ambient: 0.34,
    blobA: Color(0x2E9B8CF2),
    blobB: Color(0x1F8FD6E3),
    blobC: Color(0x1AE7A3C4),
    accentInk: Color(0xFFC1B8F5),
    green: Color(0xFF9BE3BE),
    greenInk: Color(0xFFA8E6C6),
    amber: Color(0xFFF3C98A),
    amberInk: Color(0xFFF3D29E),
  );

  static const lightTok = Tok(
    dark: false,
    bg: Color(0xFFF7F6FA),
    text: Color(0xFF1B1D2A),
    dim: Color(0x9E0D0F1A),
    glass: Color(0xB8FFFFFF),
    card: Color(0xF0FFFFFF),
    cardSolid: Color(0xFFFFFFFF),
    tile: Color(0x0D0D0F1A),
    line: Color(0x140D0F1A),
    track: Color(0x170D0F1A),
    sheet: Color(0xF0FFFFFF),
    tabBg: Color(0xC7FFFFFF),
    toastBg: Color(0xEBFFFFFF),
    chipOn: Color(0xFF2A2C3D),
    chipOnInk: Color(0xFFF7F6FA),
    cta: Color(0xFF2A2C3D),
    ctaInk: Color(0xFFF7F6FA),
    heroShade: Color(0xD9F4F3FA),
    ambient: 0.22,
    blobA: Color(0x299B8CF2),
    blobB: Color(0x298FD6E3),
    blobC: Color(0x1FE7A3C4),
    accentInk: Color(0xFF5E50B8),
    green: Color(0xFF2F8A5E),
    greenInk: Color(0xFF2A7652),
    amber: Color(0xFF9A5B1E),
    amberInk: Color(0xFF8A531F),
  );

  static Tok of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? darkTok : lightTok;
}

/// The ink on the gradient and on the warm buttons.
const kInk = Color(0xFF1E1B33);
const kGrad = LinearGradient(
    begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF9B8CF2), Color(0xFF8AA6F2), Color(0xFF8FD6E3)], stops: [0, .52, 1]);
const kWarm = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFF3C27A), Color(0xFFEFA07A)]);
const kMint = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7FD6A8), Color(0xFF6CCFC0)]);
const kAppleTile = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFB8ACF5), Color(0xFFA9DCE8)]);
const kDroidTile = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF9BE3BE), Color(0xFF6CCFC0)]);
const kDotReady = Color(0xFF9BE3BE);
const kDotLoading = Color(0xFFA9DCE8);
const kDotPaused = Color(0xFFF3C27A);
const kLive = Color(0xFFEE7B8C);

ThemeData buildTheme(Brightness b) {
  final t = b == Brightness.dark ? Tok.darkTok : Tok.lightTok;
  return ThemeData(
    brightness: b,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: t.bg,
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF9B8CF2), brightness: b, surface: t.bg),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    useMaterial3: true,
  );
}

// -- type ------------------------------------------------------------------------------------------------------------
/// A text style in one of the design's fonts. The fonts are variable: the weight goes to the wght axis too.
TextStyle tx(double size,
    {double w = 400, Color? color, String font = 'Inter', double? height, double? spacing, FontStyle? style}) {
  return TextStyle(
    fontFamily: font,
    fontSize: size,
    fontWeight: FontWeight.values[((w / 100).round() - 1).clamp(0, 8)],
    fontVariations: [FontVariation.weight(w)],
    color: color,
    height: height,
    letterSpacing: spacing ?? (font == 'Sora' ? -0.4 : null),
    fontStyle: style,
  );
}

TextStyle sora(double size, {double w = 700, Color? color, double? height}) => tx(size, w: w, color: color, font: 'Sora', height: height);
TextStyle mono(double size, {double w = 500, Color? color}) => tx(size, w: w, color: color, font: 'GeistMono');

// -- icons (24×24 stroke paths, the canvas's const I) ---------------------------------------------------------------
const Map<String, String> kIcons = {
  // Live room (06a): the design's paths
  'heart': 'M12 20.5s-8-4.6-8-10.6A4.4 4.4 0 0 1 12 7.4a4.4 4.4 0 0 1 8 2.5c0 6-8 10.6-8 10.6z',
  'send': 'M4 12l16-8-6 16-2.5-6.5z',
  'share': 'M12 15V3.5M7.5 8L12 3.5 16.5 8M5 12.5V19a1.5 1.5 0 0 0 1.5 1.5h11A1.5 1.5 0 0 0 19 19v-6.5',
  'volume': 'M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11',
  'mute': 'M4 9.5h3.5L12 5.5v13l-4.5-4H4zM16 9.5l5 5M21 9.5l-5 5',
  'smile': 'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0zM8.5 14.5a4.5 4.5 0 0 0 7 0M9 9.5h.01M15 9.5h.01',
  'pen': 'M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4',
  'live': 'M7.8 16.2a6 6 0 0 1 0-8.4M16.2 7.8a6 6 0 0 1 0 8.4M5 19a10 10 0 0 1 0-14M19 5a10 10 0 0 1 0 14M12 13.2a1.2 1.2 0 1 0 0-2.4 1.2 1.2 0 0 0 0 2.4z',
  'transfer': 'M8 20V5M4 8.5 8 4.5l4 4M16 4v15M12 15.5l4 4 4-4', // start the transfers again (the PC's Icons.js: change both together)
  'play': 'M8 5.5v13a1 1 0 0 0 1.5.86l10.4-6.5a1 1 0 0 0 0-1.72L9.5 4.64A1 1 0 0 0 8 5.5z',
  'pause': 'M7 5h3.5v14H7zM13.5 5H17v14h-3.5z',
  'close': 'M6 6l12 12M18 6L6 18',
  'link': 'M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1 1M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1-1',
  'lock': 'M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3',
  'eye': 'M2 12s3.6-6.5 10-6.5S22 12 22 12s-3.6 6.5-10 6.5S2 12 2 12zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z',
  'home': 'M4 10.5L12 4l8 6.5V20h-5.5v-5.5h-5V20H4z',
  'remote': 'M4 7h9M17 7h3M4 17h3M11 17h9M15 4.5v5M9 14.5v5',
  'gear': 'M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 13.5l1.6 1.2-2 3.4-1.9-.7a7.6 7.6 0 0 1-2.2 1.3L14.5 21h-4l-.4-2.3a7.6 7.6 0 0 1-2.2-1.3l-1.9.7-2-3.4 1.6-1.2a7.7 7.7 0 0 1 0-3l-1.6-1.2 2-3.4 1.9.7a7.6 7.6 0 0 1 2.2-1.3L10.5 3h4l.4 2.3a7.6 7.6 0 0 1 2.2 1.3l1.9-.7 2 3.4-1.6 1.2a7.7 7.7 0 0 1 0 3z',
  'gauge': 'M4.5 17a8 8 0 1 1 15 0M12 13l4-4',
  'tune': 'M4 7h10M18 7h2M4 17h4M12 17h8M16 5v4M10 15v4',
  'plus': 'M12 5v14M5 12h14',
  'minus': 'M5 12h14',
  'cc': 'M3 7a3 3 0 0 1 3-3h12a3 3 0 0 1 3 3v10a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3zM10.5 10.2a2.4 2.4 0 1 0 0 3.6M17 10.2a2.4 2.4 0 1 0 0 3.6',
  'pc': 'M3 5h18v11H3zM8 20h8M12 16v4',
  'phone': 'M7 2.5h10a1.5 1.5 0 0 1 1.5 1.5v16a1.5 1.5 0 0 1-1.5 1.5H7A1.5 1.5 0 0 1 5.5 20V4A1.5 1.5 0 0 1 7 2.5zM10.5 18.5h3',
  'iphone': 'M8 2.5h8a2 2 0 0 1 2 2v15a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2v-15a2 2 0 0 1 2-2zM10.6 5.3h2.8',
  'android': 'M7.5 2.5h9a2 2 0 0 1 2 2v15a2 2 0 0 1-2 2h-9a2 2 0 0 1-2-2v-15a2 2 0 0 1 2-2zM12 5.4h.01M10 18.6h4',
  'tablet': 'M5 2.5h14a1.5 1.5 0 0 1 1.5 1.5v16a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 20V4A1.5 1.5 0 0 1 5 2.5zM10.5 18.5h3',
  'info': 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 11v5M12 7.5v.5',
  'back10': 'M4 12a8 8 0 1 0 2.6-5.9M4 4v4h4M10 10v5M13 10h2a1 1 0 0 1 1 1v3a1 1 0 0 1-1 1h-2z',
  'fwd10': 'M20 12a8 8 0 1 1-2.6-5.9M20 4v4h-4M9 10v5M12 10h2a1 1 0 0 1 1 1v3a1 1 0 0 1-1 1h-2z',
  'search': 'M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4',
  'globe': 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM3.5 9h17M3.5 15h17M12 3c2.4 2.5 3.6 5.5 3.6 9s-1.2 6.5-3.6 9c-2.4-2.5-3.6-5.5-3.6-9s1.2-6.5 3.6-9z',
  'sun': 'M12 16a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM12 2.5v2M12 19.5v2M4.6 4.6l1.4 1.4M18 18l1.4 1.4M2.5 12h2M19.5 12h2M4.6 19.4L6 18M18 6l1.4-1.4',
  'moon': 'M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z',
  'auto': 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 3v18',
  'film': 'M4 4h16v16H4zM8 4v16M16 4v16M4 9h4M4 15h4M16 9h4M16 15h4',
  'next': 'M5 5.5v13l9-6.5zM17 5v14',
  'prev': 'M19 5.5v13l-9-6.5zM7 5v14',
  'trash': 'M4 7h16M9 7V4.5h6V7M6 7l1 13h10l1-13',
  'shield': 'M12 3l8 3v6c0 4.5-3.4 8-8 9-4.6-1-8-4.5-8-9V6z',
  'unlink': 'M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4M3 3l18 18',
  // a PC's picture (pc_look.dart; the PC's Icons.js has the same paths)
  'screen': 'M4.5 4.5h15a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-15a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2zM8 21h8M12 17.5V21',
  'telly': 'M3.5 7.5h17a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-17a1 1 0 0 1-1-1v-10a1 1 0 0 1 1-1zM8 3l4 4.5L16 3',
  'laptop': 'M5 6.5A1.5 1.5 0 0 1 6.5 5h11A1.5 1.5 0 0 1 19 6.5V15H5zM2.5 18.5h19',
  'note': 'M9 18V5.5l11-2V16M9 18a3 3 0 1 1-6 0a3 3 0 1 1 6 0zM20 16a3 3 0 1 1-6 0a3 3 0 1 1 6 0z',
  'gamepad': 'M7.5 8h9a4.5 4.5 0 0 1 4.4 5.5l-.8 3.4a2 2 0 0 1-3.4.9L14.5 15h-5l-2.2 2.8a2 2 0 0 1-3.4-.9l-.8-3.4A4.5 4.5 0 0 1 7.5 8zM8 10.5v3M6.5 12h3M15.5 11.5h.01M17.5 13h.01',
  'star': 'M12 3.5l2.6 5.4 5.9.8-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8L3.5 9.7l5.9-.8z',
  'doc': 'M6 3h8l4 4v14H6zM14 3v4h4M9 12h6M9 16h6',
  'help': 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.6.3-1 .9-1 1.6v.6M12 17v.5',
  'check': 'M5 12.5l4.5 4.5L19 7',
  'sync': 'M20 11a8 8 0 0 0-14.5-4.5M4 13a8 8 0 0 0 14.5 4.5M5 3v4h4M19 21v-4h-4',
  'alert': 'M12 3l10 18H2zM12 10v5M12 18v.5',
  'wifiOff': 'M3 3l18 18M8.5 16.5a5 5 0 0 1 7 0M5 13a10 10 0 0 1 5-2.7M19 13a10 10 0 0 0-2.6-1.8M2 9.5a15 15 0 0 1 4.3-2.6M22 9.5A15 15 0 0 0 11 5.6M12 20h.01',
  'down': 'M12 4v12M7 11l5 5 5-5M5 20h14',
  'grid': 'M4 4h6.5v6.5H4zM13.5 4H20v6.5h-6.5zM4 13.5h6.5V20H4zM13.5 13.5H20V20h-6.5z',
  'list': 'M4 6h2M10 6h10M4 12h2M10 12h10M4 18h2M10 18h10',
  'sort': 'M7 4v16M3.5 16.5L7 20l3.5-3.5M14 6h7M14 12h5M14 18h3',
  'restart': 'M4 12a8 8 0 1 0 2.6-5.9M4 4v4h4',
  'audio': 'M4 9v6h4l5 4V5L8 9zM16 9a4 4 0 0 1 0 6M18.5 6.5a7.5 7.5 0 0 1 0 11',
  'clock': 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 7v5l3 2',
  'back': 'M15 18l-6-6 6-6',
  'chevR': 'M9 6l6 6-6 6',
  'chevD': 'M6 9l6 6 6-6',
  'full': 'M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5',
  'block': 'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0zM5.6 5.6l12.8 12.8',
  'qr': 'M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h2v2h-2zM18 14h2v2h-2zM14 18h2v2h-2zM18 18h2v2h-2z',
  'camera': 'M4 8h3l2-3h6l2 3h3v11H4zM12 16.5a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7z',
  'keys': 'M3 6h18v12H3zM7 10h.01M11 10h.01M15 10h.01M7 14h10',
  // playlists (the PC's Icons.js has the same paths): the mark, the two ways through a list, the handle a row is dragged by
  'playlist': 'M4 6h12M4 11h12M4 16h7M15.5 14.2v6.1l5-3.05z',
  'shuffle': 'M3 7h3.2c5.2 0 6.4 10 11.6 10H21M18 14l3 3-3 3M3 17h3.2c1.7 0 3-.9 4.1-2.4M21 7h-3.2c-1.7 0-3 .9-4.1 2.4M18 4l3 3-3 3',
  'crossfade': 'M3 7c7 0 11 10 18 10M3 17c7 0 11-10 18-10',
  'repeat': 'M17 2.5 20.5 6 17 9.5M3.5 11V9.5A3.5 3.5 0 0 1 7 6h13.5M7 21.5 3.5 18 7 14.5M20.5 13v1.5A3.5 3.5 0 0 1 17 18H3.5',
  'repeatOne': 'M17 2.5 20.5 6 17 9.5M3.5 11V9.5A3.5 3.5 0 0 1 7 6h13.5M7 21.5 3.5 18 7 14.5M20.5 13v1.5A3.5 3.5 0 0 1 17 18H3.5M11 10.6l1.6-1.1v5.2',
  'grip': 'M9 6h.01M15 6h.01M9 12h.01M15 12h.01M9 18h.01M15 18h.01',
};
const _filled = {'play', 'pause', 'heart'};

/// A stroke icon from the design (play and pause are filled).
class Ico extends StatelessWidget {
  const Ico(this.name, {super.key, this.size = 18, this.color, this.stroke = 2});
  final String name;
  final double size;
  final Color? color;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final c = color ?? DefaultTextStyle.of(context).style.color ?? Tok.of(context).text;
    final hex = '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final op = (c.a).toStringAsFixed(3);
    final d = kIcons[name] ?? '';
    final svg = _filled.contains(name)
        ? '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="$d" fill="$hex" fill-opacity="$op"/></svg>'
        : '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="$d" fill="none" stroke="$hex" stroke-opacity="$op" '
            'stroke-width="$stroke" stroke-linecap="round" stroke-linejoin="round"/></svg>';
    return SizedBox(width: size, height: size, child: SvgPicture.string(svg, width: size, height: size));
  }
}

// -- posters ---------------------------------------------------------------------------------------------------------
/// The drawn artwork (Poster.dc.html): a sky, a sun or moon, two layers of land. Videos without a cover get one,
/// picked from their id, so a video always looks the same.
class _Art {
  const _Art(this.s1, this.s2, this.sun, this.cx, this.cy, this.r, this.glow, this.stars, this.back, this.bf, this.front, this.ff,
      [this.ring = '']);
  final String s1, s2, sun, back, bf, front, ff, ring;
  final double cx, cy, r, glow, stars;
  _Art tint({String? s1, String? s2, String? sun, String? bf, String? ff, double? cx, double? cy, double? stars, String? ring}) =>
      _Art(s1 ?? this.s1, s2 ?? this.s2, sun ?? this.sun, cx ?? this.cx, cy ?? this.cy, r, glow, stars ?? this.stars, back,
          bf ?? this.bf, front, ff ?? this.ff, ring ?? this.ring);
}

const _tos = _Art('#1A0B2E', '#C96A8C', '#F7C59A', 140, 108, 28, 120, .7,
    'M0 232V196h14v-28h12v18h10v-44h16v34h10v-22h14v38h12v-58h18v48h10v-28h14v32h12v-18h14v30h12v-10h12V300H0z', '#5A2A4C',
    'M0 262v-22h20v-16h18v26h22v-34h16v30h28v-20h20v24h24v-14h18v18h34V300H0z', '#14051C');
const _sintel = _Art('#03101C', '#2B7A9B', '#E8F8FF', 58, 78, 15, 100, .9, 'M0 220L40 150 70 190 110 116 150 185 175 156 200 190V300H0z',
    '#174A63', 'M0 262L50 212 90 244 140 198 200 250V300H0z', '#06202F');
const _bbb = _Art('#9FD3EE', '#F6E7B0', '#FFF7D6', 150, 70, 22, 110, 0, 'M0 212Q50 168 100 198T200 188V300H0z', '#8DB86A',
    'M0 252Q60 214 120 244T200 232V300H0z', '#4E7A3A');
const _cosmos = _Art('#0E0424', '#7A4C93', '#F4C59C', 108, 118, 40, 150, 1, 'M0 238Q100 198 200 238V300H0z', '#3B0D4F',
    'M0 270Q100 244 200 270V300H0z', '#160420', 'M44 128c20 18 110 16 128-6');
const _spring = _Art('#FFE4F1', '#EFA0AE', '#FFFFFF', 68, 98, 20, 100, 0, 'M0 214Q40 178 90 204T200 194V300H0z', '#EBA8C8',
    'M0 254Q70 218 130 248T200 238V300H0z', '#A2557A');
const _ed = _Art('#0B1220', '#475569', '#CBD5E1', 100, 106, 30, 110, .5,
    'M0 230h30v-40h20v25h30v-55h25v45h20v-30h25v40h30v-20h20V300H0z', '#1E293B', 'M0 266Q100 240 200 266V300H0z', '#020617');
final List<_Art> _arts = [
  _tos, _sintel, _bbb, _cosmos, _spring, _ed,
  _tos.tint(s1: '#101A2E', s2: '#5B7BA6', sun: '#E9D8A6', bf: '#2A3B57', ff: '#0B1322', cx: 60, cy: 96),
  _sintel.tint(s1: '#0E1F17', s2: '#5E9A78', sun: '#F3E6B4', bf: '#2E5A44', ff: '#0F2A1F', stars: .3),
  _cosmos.tint(s1: '#2A1810', s2: '#A9765A', sun: '#F4D3A8', bf: '#5A3A2A', ff: '#22140D', stars: .2, ring: ''),
  _ed.tint(s1: '#1E0E12', s2: '#9C5A63', sun: '#F2B8A8', bf: '#4A2329', ff: '#160709'),
  _bbb.tint(s1: '#F2C9A0', s2: '#F7E4C2', sun: '#FFF4DE', bf: '#C99A6B', ff: '#8C6440'),
  _spring.tint(s1: '#CFE3FF', s2: '#9BB8F0', sun: '#FFF3C4', bf: '#7E9BD6', ff: '#3E5A99', cx: 140),
];
const _stars = 'M18 30h1.2v1.2H18zM44 58h1v1h-1zM80 22h1.4v1.4H80zM120 44h1v1h-1zM160 18h1.2v1.2H160zM182 60h1v1h-1zM30 96h1v1h-1zM96 76h1.2v1.2H96zM140 92h1v1h-1zM172 120h1.2v1.2H172zM12 140h1v1h-1zM64 120h1v1h-1z';
final Map<int, String> _artSvg = {};

int artIndex(String id) {
  var h = 0;
  for (final u in id.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return h % _arts.length;
}

String _posterSvg(int i) => _artSvg.putIfAbsent(i, () {
      final a = _arts[i];
      return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 300" preserveAspectRatio="xMidYMid slice">'
          '<defs><linearGradient id="s" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${a.s1}"/><stop offset="1" stop-color="${a.s2}"/></linearGradient>'
          '<radialGradient id="h"><stop offset="0" stop-color="${a.sun}" stop-opacity=".85"/><stop offset=".45" stop-color="${a.sun}" stop-opacity=".22"/>'
          '<stop offset="1" stop-color="${a.sun}" stop-opacity="0"/></radialGradient></defs>'
          '<rect width="200" height="300" fill="url(#s)"/>'
          '${a.stars > 0 ? '<path d="$_stars" fill="#fff" opacity="${a.stars}"/>' : ''}'
          '<circle cx="${a.cx}" cy="${a.cy}" r="${a.glow}" fill="url(#h)"/>'
          '<circle cx="${a.cx}" cy="${a.cy}" r="${a.r}" fill="${a.sun}"/>'
          '${a.ring.isNotEmpty ? '<path d="${a.ring}" fill="none" stroke="${a.sun}" stroke-width="2" opacity=".7"/>' : ''}'
          '<path d="${a.back}" fill="${a.bf}"/><path d="${a.front}" fill="${a.ff}"/></svg>';
    });

/// Album art: a record in a soft glow over sound bars, in one of a few palettes picked from the id.
const _musicArts = [
  ('#1B1036', '#6A3FA0', '#F5B8D8'), ('#0B1A2E', '#2F6FA8', '#9EE6F0'), ('#2A0F1A', '#A3405E', '#FFD29A'),
  ('#0F2420', '#2F8A74', '#C8F5D8'), ('#16132A', '#4B4F9C', '#F3E39A'), ('#2B1A0E', '#B4683A', '#FFE1B8'),
];
const _bars = [34, 58, 44, 76, 52, 90, 66, 48, 82, 60, 40, 70, 50, 32, 62, 42];
final Map<int, String> _musicSvgs = {};

int musicIndex(String id) => artIndex(id) % _musicArts.length;

String _musicSvg(int i) => _musicSvgs.putIfAbsent(i, () {
      final (s1, s2, ac) = _musicArts[i];
      final bars = StringBuffer();
      for (var k = 0; k < _bars.length; k++) {
        bars.write('<rect x="${6 + k * 12.25}" y="${300 - _bars[k]}" width="8" height="${_bars[k] + 6}" rx="4"/>');
      }
      final grooves = [56, 50, 44, 38, 32].map((r) => '<circle cx="100" cy="122" r="$r" fill="none" stroke="#fff" stroke-opacity=".07"/>').join();
      return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 300" preserveAspectRatio="xMidYMid slice">'
          '<defs><linearGradient id="s" x1="0" y1="0" x2=".4" y2="1"><stop offset="0" stop-color="$s1"/><stop offset="1" stop-color="$s2"/></linearGradient>'
          '<radialGradient id="g"><stop offset="0" stop-color="$ac" stop-opacity=".55"/><stop offset="1" stop-color="$ac" stop-opacity="0"/></radialGradient>'
          '<linearGradient id="b" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="$ac" stop-opacity=".55"/><stop offset="1" stop-color="$ac" stop-opacity=".05"/></linearGradient>'
          '<linearGradient id="v" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#2A2638"/><stop offset=".5" stop-color="#0C0B12"/><stop offset="1" stop-color="#1E1B29"/></linearGradient></defs>'
          '<rect width="200" height="300" fill="url(#s)"/>'
          '<path d="$_stars" fill="#fff" opacity=".35"/>'
          '<circle cx="100" cy="122" r="110" fill="url(#g)"/>'
          '<g fill="url(#b)">$bars</g>'
          '<circle cx="100" cy="122" r="64" fill="url(#v)"/>$grooves'
          '<path d="M58 92a52 52 0 0 1 40-24" fill="none" stroke="#fff" stroke-opacity=".22" stroke-width="3" stroke-linecap="round"/>'
          '<circle cx="100" cy="122" r="21" fill="$ac"/><circle cx="100" cy="122" r="13" fill="none" stroke="$s1" stroke-opacity=".25"/>'
          '<circle cx="100" cy="122" r="3.2" fill="$s1"/></svg>';
    });

Color artColor(String id) {
  final s = _arts[artIndex(id)].s2;
  return Color(int.parse('FF${s.substring(1)}', radix: 16));
}

/// A video's picture: the cover from the PC when it has one, over the drawn artwork (seen while it loads, or for good).
class Poster extends StatelessWidget {
  const Poster({super.key, required this.id, this.cover = '', this.radius = 0, this.music = false, this.blur = 0});
  final String id;
  final String cover;
  final double radius;
  /// An album (only sound files): a record and sound bars instead of a landscape.
  final bool music;
  /// Soften the picture behind text (the library's hero), in logical pixels.
  final double blur;

  @override
  Widget build(BuildContext context) {
    Widget art = Stack(fit: StackFit.expand, children: [
      SvgPicture.string(music ? _musicSvg(musicIndex(id)) : _posterSvg(artIndex(id)), fit: BoxFit.cover),
      if (cover.isNotEmpty)
        Image.network(cover, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox()),
      const DecoratedBox(
          decoration: BoxDecoration(
              gradient: RadialGradient(
                  center: Alignment(0, -.44), radius: 1.1, colors: [Colors.transparent, Color(0x38000000)], stops: [.55, 1]))),
      if (blur > 0) const ColoredBox(color: Color(0x2E000000)), // and a little darker, so the text over it leads
    ]);
    if (blur > 0) {
      art = ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp), child: art);
    }
    return radius > 0 ? ClipRRect(borderRadius: BorderRadius.circular(radius), child: art) : ClipRect(child: art);
  }
}

// -- surfaces --------------------------------------------------------------------------------------------------------
/// The soft coloured light behind every screen.
class Aurora extends StatelessWidget {
  const Aurora({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    Widget blob(Color c, double w, double h) => Container(
        width: w, height: h, decoration: BoxDecoration(gradient: RadialGradient(colors: [c, c.withValues(alpha: 0)])));
    return IgnorePointer(
      child: Stack(children: [
        Positioned(left: -160, top: 320, child: blob(t.blobA, 460, 460)),
        Positioned(right: -180, top: 480, child: blob(t.blobB, 440, 440)),
        Positioned(left: 40, bottom: -200, child: blob(t.blobC, 420, 380)),
      ]),
    );
  }
}

/// A glass card: the design's .glass with its line. `blur` only where something moves behind it (tab bar, sheets).
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 18, this.padding, this.color, this.border, this.blur = false,
      this.shadow = false, this.dashed = false});
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? border;
  final bool blur;
  final bool shadow;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? t.glass,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border ?? t.line),
        boxShadow: shadow
            ? [
                BoxShadow(color: t.dark ? const Color(0x38000000) : const Color(0x1F3C328C), blurRadius: 40, offset: const Offset(0, 16)),
              ]
            : null,
      ),
      child: child,
    );
    if (!blur) return box;
    return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22), child: box));
  }
}

/// Anything you can press: it shrinks a little, like the design's .tap.
class Tap extends StatefulWidget {
  const Tap({super.key, required this.child, this.onTap, this.label, this.onLongPress});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? label;

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool down = false;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        enabled: widget.onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.onTap == null ? null : (_) => setState(() => down = true),
          onTapCancel: () => setState(() => down = false),
          onTapUp: (_) => setState(() => down = false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: AnimatedScale(
              scale: down ? .95 : 1, duration: const Duration(milliseconds: 140), curve: Curves.easeOutCubic, child: widget.child),
        ),
      );
}

/// A rounded button: gradient (primary), warm (paused / stop), mint, plain (tile) or glass.
class Btn extends StatelessWidget {
  const Btn(this.label, {super.key, this.icon, this.onTap, this.kind = 'grad', this.height = 46, this.expand = false, this.size = 14});
  final String label;
  final String? icon;
  final VoidCallback? onTap;
  final String kind; // grad | warm | mint | tile | glass | cta | text
  final double height;
  final bool expand;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final grad = {'grad': kGrad, 'warm': kWarm, 'mint': kMint}[kind];
    final ink = grad != null ? kInk : kind == 'cta' ? t.ctaInk : kind == 'text' ? t.dim : t.text;
    final bg = grad == null ? (kind == 'cta' ? t.cta : kind == 'tile' ? t.tile : kind == 'glass' ? t.glass : Colors.transparent) : null;
    final row = Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (icon != null) ...[Ico(icon!, size: size + 1, color: ink, stroke: 2.2), const SizedBox(width: 7)],
      Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(size, w: 750, color: ink))),
    ]);
    return Opacity(
      opacity: onTap == null ? .45 : 1,
      child: Tap(
        onTap: onTap,
        label: label,
        child: Container(
          height: height,
          padding: EdgeInsets.symmetric(horizontal: height * .38),
          decoration: BoxDecoration(
            gradient: grad,
            color: bg,
            borderRadius: BorderRadius.circular(height / 2),
            border: kind == 'tile' || kind == 'glass' ? Border.all(color: t.line) : null,
            boxShadow: grad != null
                ? [BoxShadow(color: (kind == 'warm' ? const Color(0x33E6966E) : kind == 'mint' ? const Color(0x386EC8AA) : const Color(0x337C6EE6)), blurRadius: 26, offset: const Offset(0, 10))]
                : null,
          ),
          child: row,
        ),
      ),
    );
  }
}

/// A round icon button (glass over a picture, or plain).
class RoundBtn extends StatelessWidget {
  const RoundBtn(this.icon, {super.key, this.onTap, this.size = 38, this.overPicture = false, this.label, this.iconSize});
  final String icon;
  final VoidCallback? onTap;
  final double size;
  final bool overPicture;
  final String? label;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Tap(
      onTap: onTap,
      label: label,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: overPicture ? const Color(0x610A0C14) : t.glass,
          border: Border.all(color: overPicture ? const Color(0x2EFFFFFF) : t.line),
        ),
        child: Center(child: Ico(icon, size: iconSize ?? size * .44, color: overPicture ? Colors.white : t.text, stroke: 2.2)),
      ),
    );
  }
}

/// A small pill of text (with an icon or a dot).
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.icon, this.dot, this.bg, this.ink, this.height = 28, this.size = 11, this.border, this.w = 700});
  final String text;
  final String? icon;
  final Color? dot;
  final Color? bg;
  final Color? ink;
  final Color? border;
  final double height;
  final double size;
  final double w;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final c = ink ?? t.text;
    return Container(
      height: height,
      padding: EdgeInsets.symmetric(horizontal: height * .36),
      decoration: BoxDecoration(color: bg ?? t.tile, borderRadius: BorderRadius.circular(height / 2), border: border == null ? null : Border.all(color: border!)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (dot != null) ...[Container(width: 5, height: 5, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)), const SizedBox(width: 4)],
        if (icon != null) ...[Ico(icon!, size: size + 1, color: c, stroke: 2.2), const SizedBox(width: 5)],
        Text(text, style: tx(size, w: w, color: c)),
      ]),
    );
  }
}

/// A filter chip: dark-on-light when picked (chipOn), glass otherwise.
class FilterChipT extends StatelessWidget {
  const FilterChipT(this.label, {super.key, this.n, required this.on, required this.onTap});
  final String label;
  final int? n;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ink = on ? t.chipOnInk : t.text;
    return Tap(
      onTap: onTap,
      label: label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
            color: on ? t.chipOn : t.glass, borderRadius: BorderRadius.circular(15), border: on ? null : Border.all(color: t.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: tx(12, w: 700, color: ink)),
          if (n != null) ...[const SizedBox(width: 5), Text('$n', style: tx(11, w: 700, color: ink.withValues(alpha: .65)))],
        ]),
      ),
    );
  }
}

/// A segmented control (grid/list, theme, phone tabs): the picked one is a solid card.
class Segments<T> extends StatelessWidget {
  const Segments({super.key, required this.items, required this.value, required this.onPick, this.height = 30, this.radius = 10});
  final List<(T, String?, String?)> items; // value, icon, label
  final T value;
  final ValueChanged<T> onPick;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(radius + 4)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (v, icon, label) in items)
          Tap(
            onTap: () => onPick(v),
            label: label,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: height,
              constraints: BoxConstraints(minWidth: label == null ? 34 : 0),
              padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 12),
              decoration: BoxDecoration(
                color: v == value ? t.cardSolid : Colors.transparent,
                borderRadius: BorderRadius.circular(radius),
                boxShadow: v == value ? const [BoxShadow(color: Color(0x24141432), blurRadius: 8, offset: Offset(0, 2))] : null,
              ),
              child: Center(
                child: label == null
                    ? Ico(icon!, size: 14, color: v == value ? t.text : t.dim)
                    : Text(label, style: tx(12, w: 700, color: v == value ? t.text : t.dim)),
              ),
            ),
          ),
      ]),
    );
  }
}

/// An on/off switch in the design's colours.
class Toggle extends StatelessWidget {
  const Toggle({super.key, required this.on, required this.onChanged});
  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return GestureDetector(
      onTap: () => onChanged(!on),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 40,
        height: 24,
        decoration: BoxDecoration(gradient: on ? kMint : null, color: on ? null : t.track, borderRadius: BorderRadius.circular(12)),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
              width: 18,
              height: 18,
              margin: const EdgeInsets.all(3),
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1))])),
        ),
      ),
    );
  }
}

/// A thin bar (progress): gradient, or one colour.
class Bar extends StatelessWidget {
  const Bar(this.value, {super.key, this.height = 4, this.color, this.track, this.gradient = kGrad});
  final double value;
  final double height;
  final Color? color;
  final Color? track;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: track ?? t.track),
          FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0, 1).toDouble(),
              child: DecoratedBox(decoration: BoxDecoration(color: color, gradient: color == null ? gradient : null))),
        ]),
      ),
    );
  }
}

/// A section title row: "Continue watching ··· 3" / "On your PC ··· See all 12 ›".
class SectionHead extends StatelessWidget {
  const SectionHead(this.title, {super.key, this.trailing, this.onTrailing, this.pad = 16});
  final String title;
  final String? trailing;
  final VoidCallback? onTrailing;
  final double pad;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: pad),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: Text(title, style: sora(15))),
        if (trailing != null)
          onTrailing == null
              ? Text(trailing!, style: tx(11.5, w: 600, color: t.dim))
              : Tap(
                  onTap: onTrailing,
                  child: Row(children: [
                    Text(trailing!, style: tx(11.5, w: 700, color: t.accentInk)),
                    const SizedBox(width: 3),
                    Ico('chevR', size: 12, color: t.accentInk, stroke: 2.4),
                  ]),
                ),
      ]),
    );
  }
}

/// A small caps label over a group (APPEARANCE, PLAYBACK ...).
Widget groupLabel(BuildContext context, String text) =>
    Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text(text.toUpperCase(), style: tx(11, w: 800, spacing: .8, color: Tok.of(context).dim)));

/// The status of a video row from the PC, in the design's words and colours.
class VState {
  const VState(this.kind, this.badge, this.label, this.ink, this.dot, this.pct, {this.bar});
  final String kind; // ready | loading | paused | error
  final String badge;
  final String label;
  final Color ink;
  final Color dot;
  final double pct;
  final Color? bar; // null = the gradient

  static VState of(BuildContext context, Map<String, dynamic> v) {
    final t = Tok.of(context);
    final p = ((v['progress'] as num?) ?? 0).toDouble();
    final pc = (p * 100).floor();
    switch (v['state']) {
      case 'ready':
        final fresh = _isNew(v);
        return VState('ready', 'Ready', fresh ? 'Ready · new' : 'Ready', t.green, kDotReady, 1, bar: kDotReady);
      case 'paused':
        return VState('paused', 'Paused', 'Paused on PC', t.amber, kDotPaused, p, bar: kDotPaused);
      case 'error':
        return VState('error', 'Error', 'Error on the PC', const Color(0xFFEE8696), kLive, p, bar: kLive);
      case 'waiting':
        return VState('loading', 'Starting', 'Finding peers', t.accentInk, kDotLoading, p);
      default:
        return VState('loading', '$pc%', '$pc% on the PC', t.accentInk, kDotLoading, p);
    }
  }

  static bool _isNew(Map<String, dynamic> v) {
    final added = (v['added'] as num?)?.toDouble() ?? 0;
    final opened = (v['opened'] as num?)?.toDouble() ?? 0;
    return opened == 0 && DateTime.now().millisecondsSinceEpoch / 1000 - added < 3 * 86400;
  }
}

/// A sheet from the bottom, in the design's shape (grabber, 36 px corners, 8 px off the edges).
Future<T?> showDeckSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x8C04050A),
      builder: (ctx) {
        final t = Tok.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Glass(
              radius: 36,
              blur: true,
              color: t.sheet,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: Container(width: 40, height: 5, margin: const EdgeInsets.only(bottom: 16), decoration: BoxDecoration(color: t.track, borderRadius: BorderRadius.circular(3)))),
                // A sheet as tall as the screen is all scroll view, so the sheet's own drag never sees a swipe down and
                // iOS has no back button: pulling down past the top closes it (Android overscrolls, iOS bounces).
                Flexible(child: _PullToClose(child: SingleChildScrollView(child: builder(ctx)))),
              ]),
            ),
          ),
        );
      },
    );

class _PullToClose extends StatefulWidget {
  const _PullToClose({required this.child});
  final Widget child;

  @override
  State<_PullToClose> createState() => _PullToCloseState();
}

class _PullToCloseState extends State<_PullToClose> {
  double pulled = 0;
  bool closed = false;

  bool _on(ScrollNotification n) {
    if (closed || n.depth != 0) return false;
    final dragging = switch (n) {
      ScrollUpdateNotification(:final dragDetails) => dragDetails != null,
      OverscrollNotification(:final dragDetails) => dragDetails != null,
      _ => false,
    };
    if (n is ScrollStartNotification || n is ScrollEndNotification) pulled = 0;
    if (n is OverscrollNotification && n.overscroll < 0 && dragging) pulled -= n.overscroll; // clamping (Android)
    final bounced = n.metrics.pixels < n.metrics.minScrollExtent ? n.metrics.minScrollExtent - n.metrics.pixels : 0.0; // iOS: its friction gives ~40 for a 90 px pull
    if (dragging && (pulled > 60 || bounced > 40)) {
      closed = true;
      Navigator.of(context).maybePop();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(onNotification: _on, child: widget.child);
}

/// The design's toast: a card that slides in under the top, with a green tick.
void toast(BuildContext context, String text, {String icon = 'check', Gradient grad = kMint}) {
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;
  late OverlayEntry e;
  e = OverlayEntry(builder: (ctx) => _Toast(text: text, icon: icon, grad: grad, done: () => e.remove()));
  overlay.insert(e);
}

class _Toast extends StatefulWidget {
  const _Toast({required this.text, required this.icon, required this.grad, required this.done});
  final String text;
  final String icon;
  final Gradient grad;
  final VoidCallback done;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 350))..forward();

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 2600), () async {
      if (!mounted) return;
      await a.reverse();
      widget.done();
    });
  }

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final top = MediaQuery.paddingOf(context).top + 56;
    return Positioned(
      left: 16,
      right: 16,
      top: top,
      child: FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, .6), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
          child: Material(
            type: MaterialType.transparency,
            child: Glass(
              radius: 22,
              blur: true,
              color: t.toastBg,
              shadow: true,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(shape: BoxShape.circle, gradient: widget.grad),
                    child: Center(child: Ico(widget.icon, size: 15, color: Colors.white, stroke: 2.6))),
                const SizedBox(width: 10),
                Expanded(child: Text(widget.text, style: tx(13.5, w: 700, color: t.text))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// -- numbers ---------------------------------------------------------------------------------------------------------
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

String rate(num n) => '${bytes(n)}/s';

/// 05:58 or 1:05:58.
String clock(double s) {
  final d = Duration(milliseconds: (s * 1000).round());
  String two(int n) => n.toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}' : '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
}

/// "7 min left" / "1 h 20 min left".
String leftText(double pos, double dur) {
  final m = ((dur - pos) / 60).ceil();
  if (m >= 60) return '${m ~/ 60} h ${m % 60} min left';
  return '${math.max(1, m)} min left';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String dayText(num epoch, {bool year = false}) {
  if (epoch <= 0) return '–';
  final d = DateTime.fromMillisecondsSinceEpoch((epoch * 1000).round());
  return '${d.day} ${_months[d.month - 1]}${year ? ' ${d.year}' : ''}';
}

String agoText(num epoch) {
  if (epoch <= 0) return '–';
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch((epoch * 1000).round()));
  if (d.inMinutes < 2) return 'Now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  if (d.inDays < 2) return 'Yesterday';
  return dayText(epoch);
}

/// The plain back chevron of the page headers (All videos, About, Phones).
class BackBtn extends StatelessWidget {
  const BackBtn({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
      onTap: onTap,
      label: 'Back',
      child: SizedBox(width: 40, height: 40, child: Center(child: Ico('back', size: 20, color: Tok.of(context).text, stroke: 2.2))));
}
