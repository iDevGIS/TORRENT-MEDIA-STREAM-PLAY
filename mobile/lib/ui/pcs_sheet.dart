// "Your PCs": the PCs this phone is paired with, to switch between (one at a time), or pair another one. The same
// idea as PC-WRAP Deck's and Desktop Deck's PC switcher. Opened from the PC chip of the top bars and from Settings.
import 'package:material_ui/material_ui.dart';

import '../deck/deck.dart';
import 'cards.dart';
import 'kit.dart';
import 'pc_look.dart';
import 'pair_screen.dart';

Future<void> showPcSwitcher(BuildContext context, Deck deck) => showDeckSheet<void>(context, (ctx) {
      final t = Tok.of(ctx);
      return ListenableBuilder(
        listenable: deck,
        builder: (ctx, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
            child: Text('Your PCs', style: sora(22, color: t.text)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text('This phone watches one PC at a time. Each PC sets its own role for it.',
                style: tx(12.5, color: t.dim, height: 1.4)),
          ),
          for (final p in deck.pcs) ...[
            _PcTile(
              look: p.agentId == deck.pc?.agentId
                  ? PcLook(icon: deck.pcIcon, color: deck.pcColor, size: 38, radius: 11)
                  : PcLook(icon: p.icon, color: p.color, size: 38, radius: 11),
              name: p.agentId == deck.pc?.agentId ? (deck.pcName.isEmpty ? p.name : deck.pcName) : p.name,
              sub: p.agentId == deck.pc?.agentId ? linkText(deck) : p.hosts.isEmpty ? '' : p.hosts.first,
              dot: p.agentId == deck.pc?.agentId ? linkDot(deck) : null,
              current: p.agentId == deck.pc?.agentId,
              onTap: () {
                Navigator.of(ctx).pop();
                if (p.agentId != deck.pc?.agentId) deck.select(p.agentId);
              },
            ),
            const SizedBox(height: 8),
          ],
          _PcTile(
            name: 'Pair another PC',
            icon: 'qr',
            accent: true,
            onTap: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => PairScreen(deck: deck, again: true)));
            },
          ),
          if (deck.pc != null) ...[
            const SizedBox(height: 10),
            Btn('Forget ${deck.pcName.isEmpty ? 'this PC' : deck.pcName}', icon: 'unlink', kind: 'text', height: 42, size: 13,
                expand: true, onTap: () async {
              Navigator.of(ctx).pop();
              await _forget(context, deck);
            }),
          ],
        ]),
      );
    });

/// Forgets the current PC on this phone, after asking. The next paired PC (if any) takes over.
Future<void> _forget(BuildContext context, Deck deck) async {
  final next = deck.pcs.where((p) => p.agentId != deck.pc?.agentId).firstOrNull;
  final ok = await showDeckSheet<bool>(context, (ctx) {
    final t = Tok.of(ctx);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Forget ${deck.pcName}?', style: sora(22, color: t.text)),
      const SizedBox(height: 8),
      Text(
          'This phone stops watching from it. To come back, pair again from the PC. The PC keeps this phone in its '
          'list until you unpair it there.${next != null ? ' The app moves on to ${next.name}.' : ''}',
          style: tx(14, color: t.dim, height: 1.5)),
      const SizedBox(height: 18),
      Btn('Forget this PC', icon: 'unlink', kind: 'warm', height: 52, size: 15, expand: true, onTap: () => Navigator.of(ctx).pop(true)),
      const SizedBox(height: 6),
      Btn('Cancel', kind: 'text', height: 44, expand: true, onTap: () => Navigator.of(ctx).pop(false)),
    ]);
  });
  if (ok == true) await deck.forget();
}

class _PcTile extends StatelessWidget {
  const _PcTile({required this.name, required this.onTap, this.sub = '', this.dot, this.current = false, this.icon = 'pc',
      this.accent = false, this.look});
  final String name, sub, icon;
  final Widget? look;
  final Color? dot;
  final bool current, accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Tap(
      onTap: onTap,
      label: current ? '$name, current' : name,
      child: Glass(
        radius: 18,
        color: t.tile,
        border: current ? t.accentInk.withValues(alpha: .6) : t.line,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          look ??
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: accent ? kGrad : null,
                  color: accent ? null : t.glass,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Center(child: Ico(icon, size: 19, color: accent ? Colors.white : t.accentInk)),
              ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(14.5, w: 700, color: t.text)),
              if (sub.isNotEmpty)
                Row(children: [
                  if (dot != null) ...[
                    Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                    const SizedBox(width: 5),
                  ],
                  Flexible(child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tx(11.5, color: t.dim))),
                ]),
            ]),
          ),
          if (current) Ico('check', size: 18, color: t.accentInk, stroke: 2.4),
        ]),
      ),
    );
  }
}
