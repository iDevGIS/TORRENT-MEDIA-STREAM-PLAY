// Subtitle style (Sound & subtitles ▸ Subtitle style): font, size, colour, outline, a shadow or a box behind, how high on
// the picture, and presets (the PC's six, then your own). The phone draws subtitles itself (SubtitleOverlay, in place of
// media_kit's plain view), and sends the style with `play` so a subtitle the PC draws into the picture matches.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../core/sub_style.dart';
import '../deck/deck.dart';
import 'kit.dart';

Color hexColor(String hex, [double alpha = 1]) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0xFFFFFF;
  return Color(0xFF000000 | v).withValues(alpha: alpha);
}

/// The fonts the phone can draw: '' = the app's own (Inter).
const kSubFonts = <(String, String)>[('', 'Default'), ('Sora', 'Sora'), ('serif', 'Serif'), ('GeistMono', 'Mono')];

/// Lines of subtitle text drawn in a style, at a font size made for the box they sit in.
class SubText extends StatelessWidget {
  const SubText(this.text, {super.key, required this.style, required this.fontSize});
  final String text;
  final SubStyle style;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final s = style;
    final box = s.back == 'box';
    final family = s.font.isEmpty ? 'Inter' : s.font;
    TextStyle base(Color c, {List<Shadow>? shadows, Paint? fg}) => TextStyle(
          fontFamily: family,
          fontSize: fontSize,
          height: 1.25,
          fontWeight: s.bold ? FontWeight.w700 : FontWeight.w500,
          fontVariations: [FontVariation.weight(s.bold ? 700 : 500)],
          color: fg == null ? c : null,
          foreground: fg,
          shadows: shadows,
        );
    final shadow = s.back == 'shadow'
        ? [Shadow(color: hexColor(s.backColor, s.backOpacity), offset: Offset(fontSize * .07, fontSize * .07), blurRadius: fontSize * .12)]
        : null;
    final edge = box ? 0.0 : s.outline * fontSize * .045;
    Widget lines = Stack(children: [
      if (edge > 0)
        Text(text,
            textAlign: TextAlign.center,
            style: base(Colors.black,
                shadows: shadow,
                fg: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = edge * 2
                  ..strokeJoin = StrokeJoin.round
                  ..color = hexColor(s.outlineColor))),
      Text(text, textAlign: TextAlign.center, style: base(hexColor(s.color), shadows: edge > 0 ? null : shadow)),
    ]);
    if (box) {
      lines = Container(
        padding: EdgeInsets.symmetric(horizontal: fontSize * .4, vertical: fontSize * .12),
        decoration: BoxDecoration(color: hexColor(s.backColor, s.backOpacity), borderRadius: BorderRadius.circular(fontSize * .18)),
        child: lines,
      );
    }
    return lines;
  }
}

/// The subtitle on the picture: the player's current lines in the phone's style (media_kit's own view is off).
class SubtitleOverlay extends StatelessWidget {
  const SubtitleOverlay({super.key, required this.player, required this.style});
  final Player player;
  final SubStyle style;

  /// The usual size for a box this tall: about 5.5 % of it, never under 12.
  static double sizeFor(double height, SubStyle s) => math.max(12.0, height * .055) * s.size;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: LayoutBuilder(
          builder: (context, c) => StreamBuilder<List<String>>(
            stream: player.stream.subtitle,
            initialData: player.state.subtitle,
            builder: (context, snap) {
              final text = [for (final l in snap.data ?? const <String>[]) if (l.trim().isNotEmpty) l.trim()].join('\n');
              if (text.isEmpty) return const SizedBox.shrink();
              return Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, c.maxHeight * (.05 + style.lift / 100)),
                  child: SubText(text, style: style, fontSize: sizeFor(c.maxHeight, style)),
                ),
              );
            },
          ),
        ),
      );
}

/// The Subtitle style sheet. Every change is kept at once (and shows on the picture behind); returns when closed.
Future<void> showSubStyleSheet(BuildContext context, Deck deck) => showDeckSheet<void>(
      context,
      (ctx) => ListenableBuilder(listenable: deck, builder: (ctx, _) => _StyleBody(deck: deck)),
    );

class _StyleBody extends StatefulWidget {
  const _StyleBody({required this.deck});
  final Deck deck;

  @override
  State<_StyleBody> createState() => _StyleBodyState();
}

class _StyleBodyState extends State<_StyleBody> {
  bool naming = false;
  final name = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void put(SubStyle s) => widget.deck.setSubStyle(s);

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final s = widget.deck.subStyle;
    Widget head(String text) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: Text(text, style: tx(13, w: 800, color: t.dim)));
    Widget valued(String label, String value) => Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(children: [
            Expanded(child: Text(label, style: tx(13, w: 800, color: t.dim))),
            Text(value, style: mono(12, color: t.text)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Subtitle style', style: sora(22, color: t.text)),
      const SizedBox(height: 14),
      // the preview: a dusk scene with two lines on it
      ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: LayoutBuilder(
            builder: (_, c) => DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF2B3A67), Color(0xFF8E5B7A), Color(0xFFE0A26B), Color(0xFF3A2E2A)],
                    stops: [0, .55, .8, 1]),
              ),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, c.maxHeight * (.06 + s.lift / 100)),
                  child: SubText('This is how subtitles will look\non every video you play', style: s, fontSize: SubtitleOverlay.sizeFor(c.maxHeight, s)),
                ),
              ),
            ),
          ),
        ),
      ),
      head('Presets'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (_, label, p) in SubStyle.presets) _Chip(label, on: s.same(p), onTap: () => put(p)),
        for (final p in widget.deck.subPresets)
          _Chip(p.name, on: s.same(p.style), onTap: () => put(p.style), onRemove: () => widget.deck.deleteSubPreset(p.name)),
        if (!naming) _Chip('Save as preset', icon: 'plus', onTap: () => setState(() => naming = true)),
      ]),
      if (naming)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [
            Expanded(
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(color: t.tile, borderRadius: BorderRadius.circular(12), border: Border.all(color: t.line)),
                child: TextField(
                  controller: name,
                  autofocus: true,
                  maxLength: 40,
                  style: tx(14, color: t.text),
                  cursorColor: t.accentInk,
                  decoration: InputDecoration.collapsed(hintText: 'Preset name', hintStyle: tx(14, color: t.dim)).copyWith(counterText: ''),
                  onSubmitted: (_) => _save(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _Chip('Save', on: true, onTap: _save),
          ]),
        ),
      head('Font'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (f, label) in kSubFonts) _Chip(label, font: f.isEmpty ? 'Inter' : f, on: s.font == f, onTap: () => put(s.copyWith(font: f))),
      ]),
      valued('Size', '${(s.size * 100).round()} %'),
      _Line(value: s.size, min: .5, max: 2.5, onChanged: (v) => put(s.copyWith(size: v))),
      head('Colour'),
      _Swatches(
        colors: const ['#FFFFFF', '#FFE14D', '#FFF4B0', '#7FE3FF', '#8CF0A6', '#FF9ECF', '#C9C9C9'],
        on: s.color,
        onPick: (c) => put(s.copyWith(color: c)),
        extra: _Chip('B', bold: true, on: s.bold, label: 'Bold', onTap: () => put(s.copyWith(bold: !s.bold))),
      ),
      Opacity(
        opacity: s.back == 'box' ? .4 : 1,
        child: IgnorePointer(
          ignoring: s.back == 'box',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            valued('Outline', s.back == 'box' ? 'With a box, none' : s.outline.toStringAsFixed(1)),
            _Line(value: s.outline, min: 0, max: 5, onChanged: (v) => put(s.copyWith(outline: v))),
            _Swatches(colors: const ['#000000', '#3A3A3A', '#1B2A6B', '#5A1A1A', '#FFFFFF'], on: s.outlineColor, onPick: (c) => put(s.copyWith(outlineColor: c))),
          ]),
        ),
      ),
      head('Behind the text'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (k, label) in const [('none', 'Nothing'), ('shadow', 'Shadow'), ('box', 'Box')])
          _Chip(label, on: s.back == k, onTap: () => put(s.copyWith(back: k))),
      ]),
      if (s.back != 'none') ...[
        const SizedBox(height: 10),
        _Swatches(colors: const ['#000000', '#1B2A6B', '#3A3A3A', '#FFFFFF'], on: s.backColor, onPick: (c) => put(s.copyWith(backColor: c))),
        valued('Opacity', '${(s.backOpacity * 100).round()} %'),
        _Line(value: s.backOpacity, min: .1, max: 1, onChanged: (v) => put(s.copyWith(backOpacity: v))),
      ],
      valued('Height on the picture', s.lift >= 1 ? '+${s.lift.round()} %' : 'Bottom'),
      _Line(value: s.lift, min: 0, max: 40, onChanged: (v) => put(s.copyWith(lift: v.roundToDouble()))),
      const SizedBox(height: 14),
      Row(children: [
        _Chip('Back to default', icon: 'restart', onTap: s.same(const SubStyle()) ? null : () => put(const SubStyle())),
      ]),
      const SizedBox(height: 12),
      Text('The picture behind shows each change as you make it. With Auto or a size, a subtitle from the video is drawn by your PC in this style, from the next moment it starts again.',
          style: tx(11.5, color: t.dim, height: 1.45)),
    ]);
  }

  void _save() {
    if (name.text.trim().isEmpty) return;
    widget.deck.saveSubPreset(name.text);
    setState(() {
      naming = false;
      name.clear();
    });
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.value, required this.min, required this.max, required this.onChanged});
  final double value, min, max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: t.accentInk,
        inactiveTrackColor: t.track,
        thumbColor: Colors.white,
        overlayShape: SliderComponentShape.noOverlay,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged),
      ),
    );
  }
}

class _Swatches extends StatelessWidget {
  const _Swatches({required this.colors, required this.on, required this.onPick, this.extra});
  final List<String> colors;
  final String on;
  final ValueChanged<String> onPick;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final c in colors)
        Tap(
          onTap: () => onPick(c),
          label: c,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: hexColor(c),
              shape: BoxShape.circle,
              border: Border.all(color: c.toUpperCase() == on.toUpperCase() ? t.accentInk : t.line, width: c.toUpperCase() == on.toUpperCase() ? 3 : 1),
            ),
            child: c.toUpperCase() == on.toUpperCase()
                ? Center(child: Ico('check', size: 15, color: hexColor(c).computeLuminance() > .5 ? kInk : Colors.white, stroke: 2.6))
                : null,
          ),
        ),
      ?extra,
    ]);
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {this.on = false, this.onTap, this.onRemove, this.icon, this.bold = false, this.font, this.label});
  final String text;
  final bool on, bold;
  final VoidCallback? onTap, onRemove;
  final String? icon, font, label;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ink = on ? kInk : t.text;
    return Opacity(
      opacity: onTap == null ? .45 : 1,
      child: Tap(
        onTap: onTap,
        onLongPress: onRemove,
        label: label ?? text,
        child: Container(
          height: 34,
          padding: EdgeInsets.only(left: 14, right: onRemove != null ? 6 : 14),
          decoration: BoxDecoration(
            gradient: on ? kGrad : null,
            color: on ? null : t.tile,
            borderRadius: BorderRadius.circular(17),
            border: on ? null : Border.all(color: t.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Ico(icon!, size: 14, color: ink), const SizedBox(width: 6)],
            Text(text, style: tx(13, w: on || bold ? 800 : 600, color: ink, font: font ?? 'Inter')),
            if (onRemove != null)
              Tap(
                onTap: onRemove,
                label: 'Delete $text',
                child: Padding(padding: const EdgeInsets.all(6), child: Ico('close', size: 12, color: ink.withValues(alpha: .7))),
              ),
          ]),
        ),
      ),
    );
  }
}
