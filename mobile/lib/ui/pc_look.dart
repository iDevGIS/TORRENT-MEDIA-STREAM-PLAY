// A PC's picture on its colour, like a channel's logo: set on the PC (Phones page ▸ Edit), sent in `state.look`.
// The ids are the PC's deck.server LOOK_ICONS / LOOK_COLORS; its PcLook.qml draws the same paths and colours.
// A PC from before (no look) shows the app's logo.
import 'package:material_ui/material_ui.dart';

import 'cards.dart';
import 'kit.dart';

const kLookIcons = {
  'screen': 'screen', 'tv': 'telly', 'laptop': 'laptop', 'home': 'home', 'film': 'film', 'music': 'note',
  'game': 'gamepad', 'star': 'star',
};

const kLookColors = {
  'violet': [Color(0xFF9B8CF2), Color(0xFF8AA6F2)],
  'sky': [Color(0xFF8AB8F2), Color(0xFF8FD6E3)],
  'mint': [Color(0xFF7FD6A8), Color(0xFF6CCFC0)],
  'lime': [Color(0xFFC7E07A), Color(0xFF8FD68A)],
  'amber': [Color(0xFFF3C27A), Color(0xFFEFA07A)],
  'coral': [Color(0xFFF09A8A), Color(0xFFEE7B8C)],
  'pink': [Color(0xFFF29AC8), Color(0xFFC79BF2)],
  'slate': [Color(0xFFA7B0C4), Color(0xFF7E889E)],
};

class PcLook extends StatelessWidget {
  const PcLook({super.key, required this.icon, required this.color, this.size = 28, this.radius = 9});
  final String icon, color;
  final double size, radius;

  @override
  Widget build(BuildContext context) {
    if (icon.isEmpty) return Logo(size: size, radius: radius);
    final pair = kLookColors[color] ?? kLookColors['violet']!;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: pair),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Center(child: Ico(kLookIcons[icon] ?? 'screen', size: size * .5, color: kInk, stroke: 2)),
    );
  }
}
