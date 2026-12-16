// Whose a playlist is: this phone's own can be changed, somebody else's only played (lib/ui/playlists_screen.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmspdeck/deck/deck.dart';
import 'package:tmspdeck/ui/playlists_screen.dart';

void main() {
  test('by: none for our own, whose for the others', () {
    expect(byOf({'id': 'a', 'name': 'Mine'}), null); // pl.lists, and a PC from before shared playlists
    expect(byOf({'id': 'a', 'mine': true, 'by': ''}), null);
    expect(byOf({'id': 'a', 'by': 'Den'}), 'by Den');
    expect(byOf({'id': 'a', 'mine': false, 'by': ''}), 'by someone else');
  });

  testWidgets("somebody else's playlist has nothing to change it with", (tester) async {
    final deck = Deck();
    for (final (by, n) in [(null, 1), ('by Ann', 0)]) {
      await tester.pumpWidget(MaterialApp(home: PlaylistScreen(key: ValueKey(n), deck: deck, id: 'x', name: 'Mix', by: by)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.bySemanticsLabel('Rename'), findsNWidgets(n));
      expect(find.bySemanticsLabel('Delete'), findsNWidgets(n));
      expect(find.text('PLAYLIST BY ANN'), findsNWidgets(1 - n));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("the others' playlists stand under this phone's own", (tester) async {
    final deck = Deck()
      ..playlists = [{'id': 'a', 'name': 'Mine', 'count': 2, 'art': const []}]
      ..sharedLists = [{'id': 'b', 'name': 'Movie night', 'count': 3, 'art': const [], 'by': 'Den'}];
    await tester.pumpWidget(MaterialApp(home: PlaylistsScreen(deck: deck)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('From others'), findsOneWidget);
    expect(find.textContaining('by Den'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Mine')).dy, lessThan(tester.getTopLeft(find.text('Movie night')).dy));
    await tester.pumpWidget(const SizedBox());
  });
}
