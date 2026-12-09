// TMSP Deck: watch the videos of your PC (TORRENT-MEDIA-STREAM-PLAY) on your phone. Design: DESIGN/tmsp-deck/,
// concept: docs/tmsp-deck-concept.md. Its version and build are always the PC app's (app/tools/version.py).
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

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
  runApp(TmspApp(deck: deck));
}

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
