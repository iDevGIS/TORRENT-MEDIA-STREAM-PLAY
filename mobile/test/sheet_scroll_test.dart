import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/ui/kit.dart';

// A sheet taller than the screen is all scroll view: it must still scroll, and pulling down at the top closes it
// (iOS has no back button; before, nothing closed the Subtitle style sheet there).
void main() {
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold(body: SizedBox.expand());
      }),
    ));
    showDeckSheet<void>(ctx, (_) => Column(children: [for (var i = 0; i < 40; i++) SizedBox(height: 60, child: Text('row $i'))]));
    await tester.pumpAndSettle();
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('a tall sheet scrolls, and a pull down at the top closes it (${platform.name})', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      await open(tester);
      await tester.drag(find.text('row 5'), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('row 0').hitTestable(), findsNothing); // scrolled
      await tester.drag(find.text('row 12'), const Offset(0, 300)); // back to the top only: stays open
      await tester.pumpAndSettle();
      expect(find.text('row 0'), findsOneWidget);
      await tester.timedDrag(find.text('row 3'), const Offset(0, 250), const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('row 0'), findsNothing); // closed
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
