// Quality (design 04b): Auto, the sizes the PC can make of this video, the sound alone, or the original file.
// Opened from the quality chip on the picture and from Settings (the default for every video). The PC makes the
// sizes only around where the phone watches (deck/hls.py); Auto follows the Wi-Fi (deck/hls_proxy.dart).
import 'package:material_ui/material_ui.dart';

import '../deck/hls_proxy.dart';
import 'kit.dart';

class QualityPick {
  const QualityPick(this.id, this.name, this.sub, this.rate);
  final String id, name, sub, rate;
}

const _sub = {'1080': 'Full HD', '720': 'HD', '480': 'saves data', '360': 'smallest'};

/// The rows of the sheet. [levels]: what the PC offered for this video (null: the usual set, as in Settings).
/// [now]: Auto's level now; [original]: what the original file is ("4K", "1080p"), if known.
List<QualityPick> qualityPicks({List<HlsLevel>? levels, HlsLevel? now, String original = ''}) {
  final ls = levels ??
      const [HlsLevel('1080', 1080, 8128000), HlsLevel('720', 720, 4128000), HlsLevel('480', 480, 1628000), HlsLevel('audio', 0, 128000)];
  final vids = ls.where((l) => !l.audio).toList();
  final range = vids.isEmpty ? '' : '${mbps(vids.last.bps).split(' ').first}–${mbps(vids.first.bps)}';
  return [
    QualityPick('auto', 'Auto', now != null && !now.audio ? 'now ${now.name} · follows your Wi-Fi' : 'follows your Wi-Fi', range),
    for (final l in ls) QualityPick(l.id, l.name.replaceAll(' only', ''), l.audio ? 'screen off' : _sub[l.id] ?? '', mbps(l.bps)),
    QualityPick('original', 'Original', original.isEmpty ? 'the file as it is' : 'the file as it is · $original', 'no change'),
  ];
}

/// Shows the sheet; the pick comes back (null: closed).
Future<String?> showQualitySheet(BuildContext context, {required String current, List<HlsLevel>? levels, HlsLevel? now, String original = '', bool setting = false}) =>
    showDeckSheet<String>(context, (ctx) {
      final t = Tok.of(ctx);
      final picks = qualityPicks(levels: levels, now: now, original: original);
      final middle = picks.sublist(1, picks.length - 1);
      Widget tile(QualityPick p) => _Tile(pick: p, on: p.id == current, onTap: () => Navigator.of(ctx).pop(p.id));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(setting ? 'Default quality' : 'Quality', style: sora(22, color: t.text)),
        const SizedBox(height: 2),
        Text(setting ? 'For every video you open. Your PC makes these sizes only around where you watch.' : 'Your PC makes these sizes only around where you watch.',
            style: tx(12.5, color: t.dim, height: 1.4)),
        const SizedBox(height: 14),
        tile(picks.first),
        for (var i = 0; i < middle.length; i += 2) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: tile(middle[i])),
            if (i + 1 < middle.length) ...[const SizedBox(width: 8), Expanded(child: tile(middle[i + 1]))],
          ]),
        ],
        const SizedBox(height: 8),
        tile(picks.last),
        const SizedBox(height: 12),
        Text('Auto and the sizes are made on your PC for this phone. Original sends the file as it is: the best picture, '
            'if the Wi-Fi and the phone keep up.', style: tx(11.5, color: t.dim, height: 1.45)),
      ]);
    });

class _Tile extends StatelessWidget {
  const _Tile({required this.pick, required this.on, required this.onTap});
  final QualityPick pick;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final ink = on ? kInk : t.text;
    return Tap(
      onTap: onTap,
      label: pick.name,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          gradient: on ? kGrad : null,
          color: on ? null : t.tile,
          borderRadius: BorderRadius.circular(20),
          border: on ? null : Border.all(color: t.line),
          boxShadow: on ? const [BoxShadow(color: Color(0x337888E6), blurRadius: 24, offset: Offset(0, 10))] : null,
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pick.name, style: sora(16, color: ink)),
              if (pick.sub.isNotEmpty) Text(pick.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, color: ink.withValues(alpha: .78))),
            ]),
          ),
          if (pick.rate.isNotEmpty) Text(pick.rate, style: mono(11.5, w: 600, color: ink.withValues(alpha: .8))),
        ]),
      ),
    );
  }
}
