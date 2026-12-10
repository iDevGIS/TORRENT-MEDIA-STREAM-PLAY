// Pairing (design 03a): scan the QR the PC shows (Phones › Pair a phone), paste the pairing link a friend sent (it
// works from anywhere: the PC's owner allows the phone first, both screens show the same three words meanwhile), or
// type the PC's address and 6-digit code (same Wi-Fi only).
// Always dark, whatever the theme: the camera's frame reads best on black. The camera starts only when you tap the
// code card. A new phone joins as a Viewer; only the PC makes a Remote.
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart' show Clipboard;
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/pair_uri.dart';
import '../deck/deck.dart';
import '../version.dart';
import 'cards.dart';
import 'kit.dart';

class PairScreen extends StatefulWidget {
  const PairScreen({super.key, required this.deck, this.again = false});
  final Deck deck;

  /// Opened from Settings ("Pair another PC"): it has a close button and goes back once paired.
  final bool again;

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> with TickerProviderStateMixin {
  bool busy = false;
  bool scanning = false;
  bool _done = false;
  String error = '';

  /// Paired through the relay: the PC's owner is deciding; these words are on both screens.
  List<String> words = const [];
  late final spin = AnimationController(vsync: this, duration: const Duration(seconds: 16))..repeat();
  late final sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat(reverse: true);

  @override
  void dispose() {
    spin.dispose();
    sweep.dispose();
    super.dispose();
  }

  Future<void> _pair(PairInfo info) async {
    setState(() {
      busy = true;
      scanning = false;
      error = '';
    });
    final err = await widget.deck.pair(info, onAsking: (w) {
      if (mounted) setState(() => words = w);
    });
    if (!mounted) return;
    setState(() {
      busy = false;
      words = const [];
      error = err == null ? '' : errorText(err);
    });
    if (err == null && widget.again) Navigator.of(context).pop();
  }

  void _scanned(String raw) {
    if (_done) return;
    _done = true;
    try {
      _pair(parsePairUri(raw));
    } on FormatException catch (e) {
      setState(() {
        error = e.message;
        scanning = false;
      });
    } finally {
      _done = false;
    }
  }

  /// A link from a friend (or from the PC's Copy link), read from the clipboard.
  Future<void> _paste() async {
    final raw = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
    if (!mounted) return;
    final at = raw.toLowerCase().indexOf('tmsp://');
    if (at < 0) {
      setState(() => error = 'Copy the pairing link first (it starts with tmsp://), then tap Paste.');
      return;
    }
    // the link may come inside a message: take it to the first space
    _scanned(raw.substring(at).split(RegExp(r'\s')).first);
  }

  Future<void> _type() async {
    final info = await showDeckSheet<PairInfo>(context, (_) => const _TypeCode());
    if (info != null) await _pair(info);
  }

  @override
  Widget build(BuildContext context) {
    final why = widget.deck.error == 'unpaired' && error.isEmpty ? errorText('unpaired') : error;
    return Theme(
      data: buildTheme(Brightness.dark),
      child: Builder(builder: (context) {
        final top = MediaQuery.paddingOf(context).top;
        final bottom = MediaQuery.paddingOf(context).bottom;
        return Scaffold(
          backgroundColor: const Color(0xFF05060B),
          body: Stack(children: [
            Positioned(left: -100, top: 120, child: _blob(const Color(0x529B8CF2), 360)),
            Positioned(right: -120, top: 300, child: _blob(const Color(0x388FD6E3), 320)),
            Positioned(
              top: top + 11,
              left: 18,
              right: 18,
              child: Row(children: [
                if (widget.again)
                  RoundBtn('close', size: 44, overPicture: true, label: 'Close', onTap: () => Navigator.of(context).pop())
                else
                  const SizedBox(width: 44),
                const Spacer(),
                Pill('Encrypted pairing', icon: 'lock', height: 32, size: 12, ink: Colors.white, bg: const Color(0x14FFFFFF), border: const Color(0x24FFFFFF)),
                const Spacer(),
                const SizedBox(width: 44),
              ]),
            ),
            Positioned.fill(
              top: top + 77,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(14, 0, 14, bottom + 24),
                child: Column(children: [
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFC4B9FA), Color(0xFFA9DCE8)]).createShader(r),
                    blendMode: BlendMode.srcIn,
                    child: Text.rich(
                        TextSpan(children: [TextSpan(text: 'Pair with ', style: sora(30, color: Colors.white)), TextSpan(text: 'your PC', style: sora(30))]),
                        textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: 10),
                  Text.rich(
                    TextSpan(children: [
                      const TextSpan(text: 'On the PC, open '),
                      TextSpan(text: 'Phones ▸ Pair a phone', style: tx(14, w: 700, color: Colors.white)),
                      const TextSpan(text: '\nand point the camera at the code.'),
                    ]),
                    textAlign: TextAlign.center,
                    style: tx(14, color: const Color(0xB8F5F6FA), height: 1.5),
                  ),
                  const SizedBox(height: 26),
                  _scanCard(),
                  const SizedBox(height: 14),
                  if (words.isEmpty)
                    Text(scanning ? 'Hold the phone steady over the code' : busy ? 'Pairing…' : 'Tap to scan the code',
                        style: tx(12.5, color: const Color(0x8CF5F6FA)))
                  else
                    _asking(),
                  if (why.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                          color: const Color(0x24F3C27A), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x59F3C27A))),
                      child: Row(children: [
                        const Ico('alert', size: 16, color: Color(0xFFF3D29E), stroke: 2.2),
                        const SizedBox(width: 10),
                        Expanded(child: Text(why, style: tx(13, w: 600, color: const Color(0xFFF3D29E), height: 1.4))),
                      ]),
                    ),
                  ],
                  const SizedBox(height: 26),
                  Glass(
                    radius: 30,
                    color: const Color(0x12FFFFFF),
                    border: const Color(0x1FFFFFFF),
                    padding: const EdgeInsets.all(18),
                    child: Column(children: [
                      Row(children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              gradient: const LinearGradient(colors: [Color(0x337C6EE6), Color(0x4D22D3EE)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
                          child: const Center(child: Ico('link', size: 20, color: Colors.white)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Got a link from a friend?', style: tx(15, w: 700, color: Colors.white)),
                            const SizedBox(height: 2),
                            Text('It works once, for 5 minutes, from anywhere.', style: tx(12.5, color: const Color(0x9EF5F6FA))),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      Btn('Paste pairing link', icon: 'link', height: 52, size: 15, expand: true, onTap: busy ? null : _paste),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  Glass(
                    radius: 30,
                    color: const Color(0x12FFFFFF),
                    border: const Color(0x1FFFFFFF),
                    padding: const EdgeInsets.all(18),
                    child: Column(children: [
                      Row(children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              gradient: const LinearGradient(colors: [Color(0x337C6EE6), Color(0x4D22D3EE)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
                          child: const Center(child: Ico('keys', size: 20, color: Colors.white)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('No camera?', style: tx(15, w: 700, color: Colors.white)),
                            const SizedBox(height: 2),
                            Text("Type the PC's address and the 6-digit code it shows.", style: tx(12.5, color: const Color(0x9EF5F6FA))),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      Btn('Type the code', kind: 'glass', height: 52, size: 15, expand: true, onTap: busy ? null : _type),
                      const SizedBox(height: 12),
                      Text.rich(
                        TextSpan(children: [
                          const TextSpan(text: 'New phones join as '),
                          TextSpan(text: 'Viewer', style: tx(12, w: 700, color: Colors.white)),
                          const TextSpan(text: ' · only the PC can make a Remote'),
                        ]),
                        textAlign: TextAlign.center,
                        style: tx(12, color: const Color(0x9EF5F6FA)),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  Text('TMSP Deck $kAppVersion ($kAppBuild)', style: tx(11.5, color: const Color(0x73F5F6FA))),
                ]),
              ),
            ),
          ]),
        );
      }),
    );
  }

  /// Through the relay: the PC asks its owner, who checks these words with you.
  Widget _asking() => Glass(
        radius: 22,
        color: const Color(0x14FFFFFF),
        border: const Color(0x29FFFFFF),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(children: [
          Text('Waiting for the PC to let you in', style: tx(14, w: 700, color: Colors.white)),
          const SizedBox(height: 4),
          Text("Its owner sees this phone's name and these words. Tell them the words match.",
              textAlign: TextAlign.center, style: tx(12.5, color: const Color(0x9EF5F6FA), height: 1.4)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: const Color(0x1FFFFFFF), borderRadius: BorderRadius.circular(10)),
            child: Text(words.join(' · '), style: mono(17, w: 600, color: Colors.white)),
          ),
        ]),
      );

  Widget _blob(Color c, double size) => IgnorePointer(
        child: Container(width: size, height: size, decoration: BoxDecoration(gradient: RadialGradient(colors: [c, c.withValues(alpha: 0)]))),
      );

  /// The code card: the logo on white until you tap it, then the camera inside it, with the scan line.
  Widget _scanCard() => Tap(
        onTap: busy || scanning ? null : () => setState(() => scanning = true),
        label: 'Scan the pairing code',
        child: SizedBox(
          width: 270,
          height: 270,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: -18,
              top: -18,
              right: -18,
              bottom: -18,
              child: RotationTransition(
                turns: spin,
                child: Opacity(
                  opacity: .32,
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(44),
                        gradient: const SweepGradient(colors: [Color(0xFF9B8CF2), Color(0xFF8FD6E3), Color(0xFFE7A3C4), Color(0xFF9B8CF2)]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                    color: const Color(0x8C0A0C14), borderRadius: BorderRadius.circular(34), border: Border.all(color: const Color(0x29FFFFFF))),
              ),
            ),
            Positioned.fill(
              left: 26,
              top: 26,
              right: 26,
              bottom: 26,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 50, offset: Offset(0, 20))],
                ),
                clipBehavior: Clip.antiAlias,
                child: scanning
                    ? MobileScanner(onDetect: (cap) {
                        for (final b in cap.barcodes) {
                          final v = b.rawValue;
                          if (v != null && v.toLowerCase().startsWith('tmsp://')) {
                            _scanned(v);
                            return;
                          }
                        }
                      })
                    : Center(
                        child: busy
                            ? const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFF7C6EE6)))
                            : Column(mainAxisSize: MainAxisSize.min, children: [
                                const Ico('qr', size: 92, color: Color(0xFF0B0D12), stroke: 1.6),
                                const SizedBox(height: 12),
                                Container(
                                    decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(13), border: Border.all(color: Colors.white, width: 3)),
                                    child: const Logo(size: 40, radius: 11)),
                              ]),
                      ),
              ),
            ),
            if (scanning || busy)
              AnimatedBuilder(
                animation: sweep,
                builder: (_, _) => Positioned(
                  left: 18,
                  right: 18,
                  top: 30 + 206 * Curves.easeInOut.transform(sweep.value),
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      gradient: const LinearGradient(colors: [Colors.transparent, Color(0xFFC4B9FA), Color(0xFFA9DCE8), Colors.transparent]),
                      boxShadow: const [BoxShadow(color: Color(0x669B8CF2), blurRadius: 18, spreadRadius: 4)],
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
}

class _TypeCode extends StatefulWidget {
  const _TypeCode();

  @override
  State<_TypeCode> createState() => _TypeCodeState();
}

class _TypeCodeState extends State<_TypeCode> {
  final host = TextEditingController();
  final code = TextEditingController();
  String error = '';

  @override
  void dispose() {
    host.dispose();
    code.dispose();
    super.dispose();
  }

  Widget _field(String label, TextEditingController c, TextInputType type, String hint) {
    final t = Tok.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: tx(12, w: 800, color: t.dim)),
      const SizedBox(height: 6),
      Glass(
        radius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: SizedBox(
          height: 48,
          child: Center(
            child: TextField(
              controller: c,
              keyboardType: type,
              style: label.contains('code') ? mono(18, w: 600, color: t.text) : tx(15, color: t.text),
              cursorColor: t.accentInk,
              decoration: InputDecoration.collapsed(hintText: hint, hintStyle: tx(15, color: t.dim)),
            ),
          ),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Type the code', style: sora(22, color: t.text)),
        const SizedBox(height: 4),
        Text("The PC's Pair dialog shows a 6-digit code. Its address is in the PC's network settings (for example 192.168.1.20).",
            style: tx(12.5, color: t.dim, height: 1.45)),
        const SizedBox(height: 16),
        _field('PC address', host, TextInputType.url, '192.168.1.20'),
        const SizedBox(height: 12),
        _field('6-digit code', code, TextInputType.number, '000000'),
        if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error, style: tx(13, w: 600, color: t.amber))),
        const SizedBox(height: 18),
        Btn('Pair', icon: 'link', height: 52, size: 15, expand: true, onTap: () {
          try {
            Navigator.of(context).pop(manualPairInfo(hosts: host.text, port: '', code: code.text));
          } on FormatException catch (e) {
            setState(() => error = e.message);
          }
        }),
      ]),
    );
  }
}
