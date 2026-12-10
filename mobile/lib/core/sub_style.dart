// How subtitles look on the phone: the same shape and presets as the PC's (app/p2pstream/subtitles.py), so the style
// can go to the PC with `play` and a subtitle it draws into the picture (Auto / a size) looks the same as one the
// phone draws itself (a subtitle file, or the original file's own subtitles).
import 'dart:convert';

class SubStyle {
  const SubStyle({
    this.font = '',
    this.size = 1.0,
    this.color = '#FFFFFF',
    this.bold = false,
    this.outline = 2.0,
    this.outlineColor = '#000000',
    this.back = 'none',
    this.backColor = '#000000',
    this.backOpacity = 0.6,
    this.lift = 0,
  });

  /// '' = the app's own font.
  final String font;

  /// x the usual size, 0.5 to 2.5.
  final double size;
  final String color;
  final bool bold;

  /// The outline's width, 0 to 5 (none with a box).
  final double outline;
  final String outlineColor;

  /// none | shadow | box
  final String back;
  final String backColor;
  final double backOpacity;

  /// % of the picture's height above the usual place, 0 to 40.
  final double lift;

  static final _hex = RegExp(r'^#[0-9A-Fa-f]{6}$');

  factory SubStyle.fromJson(Object? raw) {
    var m = raw;
    if (m is String) {
      try {
        m = m.isEmpty ? null : jsonDecode(m);
      } catch (_) {
        m = null;
      }
    }
    if (m is! Map) return const SubStyle();
    double n(String k, double d, double lo, double hi) => ((m as Map)[k] is num ? (m[k] as num).toDouble() : d).clamp(lo, hi);
    String c(String k, String d) => (m as Map)[k] is String && _hex.hasMatch(m[k] as String) ? (m[k] as String).toUpperCase() : d;
    return SubStyle(
      font: (m['font'] is String ? m['font'] as String : '').trim(),
      size: n('size', 1.0, 0.5, 2.5),
      color: c('color', '#FFFFFF'),
      bold: m['bold'] == true,
      outline: n('outline', 2.0, 0, 5),
      outlineColor: c('outlineColor', '#000000'),
      back: const ['none', 'shadow', 'box'].contains(m['back']) ? m['back'] as String : 'none',
      backColor: c('backColor', '#000000'),
      backOpacity: n('backOpacity', 0.6, 0, 1),
      lift: n('lift', 0, 0, 40),
    );
  }

  Map<String, Object> toJson() => {
        'font': font, 'size': size, 'color': color, 'bold': bold, 'outline': outline, 'outlineColor': outlineColor,
        'back': back, 'backColor': backColor, 'backOpacity': backOpacity, 'lift': lift,
      };

  SubStyle copyWith({String? font, double? size, String? color, bool? bold, double? outline, String? outlineColor,
          String? back, String? backColor, double? backOpacity, double? lift}) =>
      SubStyle(
        font: font ?? this.font, size: size ?? this.size, color: color ?? this.color, bold: bold ?? this.bold,
        outline: outline ?? this.outline, outlineColor: outlineColor ?? this.outlineColor, back: back ?? this.back,
        backColor: backColor ?? this.backColor, backOpacity: backOpacity ?? this.backOpacity, lift: lift ?? this.lift,
      );

  /// Same look (sliders leave tiny fractions, so numbers are compared rounded).
  bool same(SubStyle o) => jsonEncode(_rounded()) == jsonEncode(o._rounded());
  Map<String, Object> _rounded() => toJson().map((k, v) => MapEntry(k, v is double ? (v * 100).round() : v));

  /// The built-in presets (the PC's subtitles.PRESETS): id, name, style.
  static const presets = <(String, String, SubStyle)>[
    ('default', 'Default', SubStyle()),
    ('large', 'Large', SubStyle(size: 1.35, outline: 2.5)),
    ('yellow', 'Yellow', SubStyle(color: '#FFE14D', outline: 2.5)),
    ('box', 'Box', SubStyle(back: 'box', backOpacity: 0.65, outline: 0)),
    ('shadow', 'Soft shadow', SubStyle(back: 'shadow', outline: 1, backOpacity: 0.8)),
    ('cinema', 'Cinema', SubStyle(color: '#F2F2F2', size: 0.9, outline: 1.5, back: 'shadow', backOpacity: 0.5, lift: 4)),
  ];
}

/// One of your own presets.
class SubPreset {
  const SubPreset(this.name, this.style);
  final String name;
  final SubStyle style;

  Map<String, Object> toJson() => {'name': name, 'style': style.toJson()};

  /// Your presets from the store: names unique (the last kept), at most 24.
  static List<SubPreset> listFrom(String? raw) {
    final out = <String, SubPreset>{};
    try {
      for (final p in (raw == null || raw.isEmpty ? const [] : jsonDecode(raw) as List)) {
        final name = p is Map && p['name'] is String ? (p['name'] as String).trim() : '';
        if (name.isEmpty) continue;
        out.remove(name);
        out[name] = SubPreset(name.length > 40 ? name.substring(0, 40) : name, SubStyle.fromJson(p['style']));
      }
    } catch (_) {}
    final all = out.values.toList();
    return all.length > 24 ? all.sublist(all.length - 24) : all;
  }

  static String listJson(List<SubPreset> ps) => jsonEncode([for (final p in ps) p.toJson()]);
}
