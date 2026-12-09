// TMSP Deck: watch the videos of your PC (TORRENT-MEDIA-STREAM-PLAY) on your phone. Design: DESIGN/tmsp-deck/,
// concept: docs/tmsp-deck-concept.md. Its version and build are always the PC app's (app/tools/version.py).
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'deck/deck.dart';
import 'ui/library_screen.dart';
import 'ui/pair_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final deck = Deck()..start();
  runApp(TmspApp(deck: deck));
}

class TmspApp extends StatelessWidget {
  const TmspApp({super.key, required this.deck});
  final Deck deck;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'TMSP Deck',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: ListenableBuilder(
          listenable: deck,
          builder: (context, _) => switch (deck.status) {
            DeckStatus.starting => const Scaffold(body: SizedBox()),
            DeckStatus.unpaired => PairScreen(deck: deck),
            _ => LibraryScreen(deck: deck),
          },
        ),
      );
}
