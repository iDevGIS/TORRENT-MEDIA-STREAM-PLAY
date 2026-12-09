// About this phone and its PC: the role the PC gave it, the versions (one version and build for Windows, Android and
// iOS: app/tools/version.py), and forgetting the PC.
import 'package:material_ui/material_ui.dart';

import '../deck/deck.dart';
import '../version.dart';
import 'theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.deck});
  final Deck deck;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return ListenableBuilder(
      listenable: deck,
      builder: (context, _) {
        final pcVer = deck.pcVersion;
        final same = pcVer.isEmpty || pcVer == '$kAppVersion ($kAppBuild)';
        return Scaffold(
          appBar: AppBar(title: const Text('Settings'), backgroundColor: t.bg),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            _Group(children: [
              _Row('PC', deck.pcName.isEmpty ? '–' : deck.pcName),
              _Row('Status', deck.status == DeckStatus.online ? 'Connected' : 'Not connected'),
              _Row('Role', deck.isRemote ? 'Remote' : 'Viewer'),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 18),
              child: Text(
                  deck.isRemote
                      ? 'A Remote can also stop and start videos and set speed limits. Only the PC changes roles.'
                      : 'A Viewer watches every video on the PC. Only the PC can make this phone a Remote.',
                  style: TextStyle(color: t.dim, fontSize: 13, height: 1.35)),
            ),
            _Group(children: [
              _Row('TMSP Deck', '$kAppVersion ($kAppBuild)'),
              _Row('The PC', pcVer.isEmpty ? '–' : pcVer),
            ]),
            if (!same)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                child: Text('The PC and this phone have different versions. Update the older one so they keep working together.',
                    style: TextStyle(color: t.amber, fontSize: 13, height: 1.35)),
              ),
            const SizedBox(height: 28),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent, minimumSize: const Size.fromHeight(48)),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Forget this PC?'),
                    content: const Text('This phone stops watching from it. To come back, pair again from the PC. '
                        'The PC keeps this phone in its list until you unpair it there.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                      TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Forget')),
                    ],
                  ),
                );
                if (ok == true) {
                  await deck.forget();
                  if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                }
              },
              child: const Text('Forget this PC'),
            ),
          ]),
        );
      },
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Container(
      decoration: BoxDecoration(color: t.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: t.line)),
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Divider(height: 1, color: t.line),
          children[i],
        ],
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.k, this.v);
  final String k, v;

  @override
  Widget build(BuildContext context) {
    final t = Tok.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(children: [
        Text(k, style: TextStyle(color: t.dim)),
        const Spacer(),
        Flexible(child: Text(v, textAlign: TextAlign.right, style: TextStyle(color: t.text, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}
