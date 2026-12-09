// Pairing: scan the QR the PC shows (Phones › Pair a phone), or type its address and 6-digit code.
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/pair_uri.dart';
import '../deck/deck.dart';
import '../version.dart';
import 'theme.dart';

class PairScreen extends StatefulWidget {
  const PairScreen({super.key, required this.deck});
  final Deck deck;

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  bool busy = false;
  String error = '';

  Future<void> _pair(PairInfo info) async {
    setState(() {
      busy = true;
      error = '';
    });
    final err = await widget.deck.pair(info);
    if (!mounted) return;
    setState(() {
      busy = false;
      error = err == null ? '' : errorText(err);
    });
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _ScanPage()));
    if (raw == null) return;
    try {
      await _pair(parsePairUri(raw));
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  Future<void> _type() async {
    final info = await showModalBottomSheet<PairInfo>(
        context: context, isScrollControlled: true, builder: (_) => const _TypeCodeSheet());
    if (info != null) await _pair(info);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    final why = widget.deck.error == 'unpaired' ? errorText('unpaired') : error;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(colors: [Color(0xFF6C77F0), Color(0xFF5FD39A)])),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
            ),
            const SizedBox(height: 24),
            Text('TMSP Deck', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: t.text)),
            const SizedBox(height: 8),
            Text("Watch your PC's videos on this phone, even while they download.",
                style: TextStyle(fontSize: 16, height: 1.4, color: t.dim)),
            const SizedBox(height: 28),
            for (final (n, s) in [
              (1, 'On the PC, open TORRENT-MEDIA-STREAM-PLAY › Phones › Pair a phone.'),
              (2, 'Keep this phone on the same Wi-Fi as the PC.'),
              (3, 'Scan the code. The phone joins as a Viewer; the PC can make it a Remote.'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(radius: 12, backgroundColor: t.tile, child: Text('$n', style: TextStyle(fontSize: 12, color: t.accent, fontWeight: FontWeight.w700))),
                  const SizedBox(width: 12),
                  Expanded(child: Text(s, style: TextStyle(fontSize: 14.5, height: 1.4, color: t.text))),
                ]),
              ),
            const Spacer(),
            if (why.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(why, style: TextStyle(color: t.amber, fontSize: 14, height: 1.35)),
              ),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: t.cta, foregroundColor: t.ctaInk,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                onPressed: busy ? null : _scan,
                icon: busy
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.ctaInk))
                    : const Icon(Icons.qr_code_scanner_rounded),
                label: Text(busy ? 'Pairing…' : 'Scan to pair', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: busy ? null : _type,
                child: Text('No camera? Type the code', style: TextStyle(color: t.dim)),
              ),
            ),
            Center(child: Text('TMSP Deck $kAppVersion ($kAppBuild)', style: TextStyle(fontSize: 11.5, color: t.dim))),
          ]),
        ),
      ),
    );
  }
}

class _ScanPage extends StatefulWidget {
  const _ScanPage();
  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  bool done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Scan the PC\'s code')),
        body: Stack(children: [
          MobileScanner(onDetect: (cap) {
            if (done) return;
            for (final b in cap.barcodes) {
              final v = b.rawValue;
              if (v != null && v.toLowerCase().startsWith('tmsp://')) {
                done = true;
                Navigator.of(context).pop(v);
                return;
              }
            }
          }),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(border: Border.all(color: Colors.white70, width: 2), borderRadius: BorderRadius.circular(24)),
            ),
          ),
        ]),
      );
}

class _TypeCodeSheet extends StatefulWidget {
  const _TypeCodeSheet();
  @override
  State<_TypeCodeSheet> createState() => _TypeCodeSheetState();
}

class _TypeCodeSheetState extends State<_TypeCodeSheet> {
  final host = TextEditingController();
  final code = TextEditingController();
  String error = '';

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Type the code', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: t.text)),
        const SizedBox(height: 6),
        Text("The PC's Pair dialog shows a 6-digit code. Its address is in the PC's network settings (for example 192.168.1.20).",
            style: TextStyle(color: t.dim, height: 1.35)),
        const SizedBox(height: 16),
        TextField(controller: host, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'PC address')),
        const SizedBox(height: 10),
        TextField(controller: code, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '6-digit code')),
        if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error, style: TextStyle(color: t.amber))),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () {
              try {
                Navigator.of(context).pop(manualPairInfo(hosts: host.text, port: '', code: code.text));
              } on FormatException catch (e) {
                setState(() => error = e.message);
              }
            },
            child: const Text('Pair'),
          ),
        ),
      ]),
    );
  }
}
