// A playlist while it plays: the order its items play in and the steps through it. The same rules as the PC's
// playlists.py (`play_order`, `step`), so a list plays alike on the PC, the phone and the web page. No Flutter here.
import 'dart:math';

/// off | all | one
const kRepeat = ['off', 'all', 'one'];

/// The order a list of [count] items plays in, beginning with [start]: as listed (the earlier ones are behind it, for
/// Previous), or shuffled with [start] first.
List<int> playOrder(int count, int start, bool shuffle, [Random? rnd]) {
  if (count <= 0) return [];
  start = start.clamp(0, count - 1);
  if (!shuffle) return [for (var i = 0; i < count; i++) i];
  final rest = [for (var i = 0; i < count; i++) if (i != start) i]..shuffle(rnd ?? Random());
  return [start, ...rest];
}

/// The place in [order] after [at] moved [by] (+1 next, -1 previous), or -1 = the list is over. Previous at the first
/// item stays there. Repeat "one" only matters when a file ends by itself: the caller plays the same one again.
int stepOrder(List<int> order, int at, int by, String repeat) {
  final n = order.length;
  if (n == 0) return -1;
  final to = at + by;
  if (to >= 0 && to < n) return to;
  if (repeat == 'all') return (to % n + n) % n;
  return by > 0 ? -1 : 0;
}

/// One thing in a playlist: a file of a video on the PC ([file] -1 = a video of one file).
class QueueItem {
  const QueueItem({required this.id, required this.file, this.title = '', this.sub = '', this.art = '', this.music = false,
      this.ready = false, this.gone = false, this.length = 0});

  factory QueueItem.from(Map<String, dynamic> j) => QueueItem(
      id: j['id'] as String? ?? '', file: (j['file'] as num?)?.toInt() ?? -1, title: j['title'] as String? ?? '',
      sub: j['sub'] as String? ?? '', art: j['art'] as String? ?? '', music: j['music'] == true, ready: j['ready'] == true,
      gone: j['gone'] == true, length: (j['length'] as num?)?.toDouble() ?? 0);

  final String id;
  final int file;
  final String title, sub;

  /// The cover's key on the PC (`<video>` or `<video>:<file>`), '' for none.
  final String art;
  final bool music, ready;

  /// The video left the PC's library: it stays in the list, and playing steps over it.
  final bool gone;
  final double length;
}

/// The playlist that plays: its items as they were when it started, the order, and the place in it.
class PlayQueue {
  PlayQueue({required this.id, required this.name, required this.items, int start = 0, bool shuffle = false, Random? rnd})
      : _rnd = rnd,
        order = playOrder(items.length, start, shuffle, rnd),
        pos = shuffle || items.isEmpty ? 0 : start.clamp(0, items.length - 1);

  final String id, name;
  final List<QueueItem> items;
  final Random? _rnd;
  List<int> order;

  /// The place in [order] of what plays.
  int pos;

  int get count => items.length;

  /// What plays: its place in the list, and the item.
  int get at => order[pos];
  QueueItem get now => items[at];

  /// "3 of 12": how far through the order.
  int get no => pos + 1;

  /// Where a step [by] would land in [order], stepping over items that are gone: -1 = nowhere (the list is over, or
  /// nothing in it can play). The same place as now = play it again from its start.
  int peek(int by, String repeat) {
    var p = pos;
    for (var tries = 0; tries < order.length; tries++) {
      final to = stepOrder(order, p, by, repeat);
      if (to < 0) return -1;
      if (!items[order[to]].gone) return to;
      if (to == p) return -1; // stuck on a gone one at the edge
      p = to;
    }
    return -1;
  }

  /// Steps [by]; the new place, or -1 when there is none (nothing changes then).
  int move(int by, String repeat) {
    final to = peek(by, repeat);
    if (to >= 0) pos = to;
    return to;
  }

  /// Plays the list's item [index] next (a row picked). False when it is not there or gone.
  bool jump(int index) {
    final to = order.indexOf(index);
    if (to < 0 || items[index].gone) return false;
    pos = to;
    return true;
  }

  /// Shuffle switched while it plays: the rest shuffled after what plays, or back in the list's order from it.
  void shuffle(bool on) {
    final here = at;
    order = playOrder(items.length, here, on, _rnd);
    pos = on ? 0 : here;
  }

  /// The first place that can play from where it stands (the start item may be gone): false = none.
  bool settle() {
    if (items.isEmpty) return false;
    if (!now.gone) return true;
    return move(1, 'off') >= 0;
  }
}
