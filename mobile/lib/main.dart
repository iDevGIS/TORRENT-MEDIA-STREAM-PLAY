// TMSP Deck: watch the videos of your PC (TORRENT-MEDIA-STREAM-PLAY) on your phone. Design: DESIGN/tmsp-deck/,
// concept: docs/tmsp-deck-concept.md. Its version and build are always the PC app's (app/tools/version.py).
import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/share.dart';
import 'deck/deck.dart';
import 'deck/playback.dart';
import 'ui/kit.dart';
import 'ui/pair_screen.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await Playback.init(); // plays on with the screen off or in another app
  // the design's fonts are bundled (SIL Open Font License): their licences go on the licences page
  for (final f in ['Sora', 'Inter', 'GeistMono']) {
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks([f], await rootBundle.loadString('assets/fonts/OFL-$f.txt'));
    });
  }
  final deck = Deck()..start();
  // a share link (https://link.idevgis.com/<host key>#/<video>...) the system gave this app: the one that opened it
  // and every one after
  AppLinks().uriLinkStream.listen((u) => unawaited(_openLink(deck, u)), onError: (_) {});
  runApp(TmspApp(deck: deck));
}

/// A video of a PC this phone is paired with opens here; anything else at that address (another PC's video, an
/// invite, the page itself) is the Link page's, in a browser.
Future<void> _openLink(Deck deck, Uri u) async {
  u = fromAppLink(u) ?? u; // the Link page's Open in TMSP Deck button
  for (var i = 0; i < 100 && deck.status == DeckStatus.starting; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100)); // the saved PCs are still being read
  }
  if (u.scheme != 'https' || deck.openShared(u)) return;
  // never the same link twice in a row: sent out and handed back by the system, it would go round for ever
  final now = DateTime.now();
  if (_sentOut == u.toString() && now.difference(_sentAt) < const Duration(seconds: 10)) return;
  _sentOut = u.toString();
  _sentAt = now;
  try {
    if (Platform.isAndroid) {
      // Android gives this app every link of that site, a Custom Tab's too: MainActivity names the browser itself
      await const MethodChannel('tmsp/browser').invokeMethod<bool>('open', u.toString());
    } else {
      await launchUrl(u, mode: LaunchMode.externalApplication); // iOS gives an app's own link to Safari
    }
  } on Object {
    // no browser to show it
  }
}

String _sentOut = '';
DateTime _sentAt = DateTime.fromMillisecondsSinceEpoch(0);

class TmspApp extends StatelessWidget {
  const TmspApp({super.key, required this.deck});
  final Deck deck;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: deck,
        builder: (context, _) => MaterialApp(
          title: 'TMSP Deck',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: deck.themeMode,
          builder: (context, child) {
            final dark = Theme.of(context).brightness == Brightness.dark;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                  .copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent),
              child: child!,
            );
          },
          home: switch (deck.status) {
            DeckStatus.starting => const Scaffold(body: SizedBox()),
            DeckStatus.unpaired => PairScreen(deck: deck),
            _ => Shell(deck: deck),
          },
        ),
      );
}
