import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/core/queue.dart';

QueueItem it(String id, {int file = -1, bool gone = false}) => QueueItem(id: id, file: file, gone: gone);

void main() {
  test('the order: as listed, or shuffled with the start first', () {
    expect(playOrder(0, 0, false), isEmpty);
    expect(playOrder(4, 2, false), [0, 1, 2, 3]);
    final o = playOrder(6, 4, true, Random(1));
    expect(o.first, 4);
    expect([...o]..sort(), [0, 1, 2, 3, 4, 5]);
    expect(playOrder(3, 9, true, Random(1)).first, 2); // a start past the end is the last one
  });

  test('a step: next, previous, the ends, repeat all', () {
    final o = [0, 1, 2];
    expect(stepOrder(o, 0, 1, 'off'), 1);
    expect(stepOrder(o, 2, 1, 'off'), -1); // over
    expect(stepOrder(o, 0, -1, 'off'), 0); // previous at the first stays
    expect(stepOrder(o, 2, 1, 'all'), 0);
    expect(stepOrder(o, 0, -1, 'all'), 2);
    expect(stepOrder(o, 2, 1, 'one'), -1); // "one" is the caller's: Next still moves on, and the end is the end
    expect(stepOrder([], 0, 1, 'all'), -1);
    expect(stepOrder([0], 0, 1, 'all'), 0); // a list of one goes round to itself
  });

  test('a queue plays from the item picked and steps over what is gone', () {
    final q = PlayQueue(id: 'p', name: 'Mix', items: [it('a'), it('b', gone: true), it('c'), it('d', gone: true)], start: 0);
    expect(q.settle(), true);
    expect((q.at, q.no, q.count), (0, 1, 4));
    expect(q.move(1, 'off'), 2); // over b
    expect(q.now.id, 'c');
    expect(q.peek(1, 'off'), -1); // d is gone and it is the last
    expect(q.move(1, 'off'), -1);
    expect(q.now.id, 'c'); // nothing changed
    expect(q.move(1, 'all'), 0); // round, over d
    expect(q.move(-1, 'all'), 2); // back round, over d
    expect(q.move(-1, 'off'), 0); // over b
    expect(q.move(-1, 'off'), 0); // the first: the same place = from its start
    expect(q.jump(1), false); // gone
    expect(q.jump(2), true);
    expect(q.at, 2);
  });

  test('a queue that starts on a gone item moves to the first that plays; none = it does not start', () {
    final q = PlayQueue(id: 'p', name: 'Mix', items: [it('a', gone: true), it('b')], start: 0);
    expect(q.settle(), true);
    expect(q.now.id, 'b');
    expect(PlayQueue(id: 'p', name: 'x', items: [it('a', gone: true)]).settle(), false);
    expect(PlayQueue(id: 'p', name: 'x', items: const []).settle(), false);
  });

  test('shuffle: the start first and every item once; switched while it plays keeps what plays', () {
    final q = PlayQueue(id: 'p', name: 'Mix', items: [for (final c in 'abcdef'.split('')) it(c)], start: 3, shuffle: true, rnd: Random(7));
    expect((q.at, q.no), (3, 1));
    final seen = [q.at];
    while (q.move(1, 'off') >= 0) {
      seen.add(q.at);
    }
    expect(seen.length, 6);
    expect(seen.toSet().length, 6);
    q.shuffle(false); // back in the list's order, from what plays
    expect(q.order, [0, 1, 2, 3, 4, 5]);
    expect(q.pos, q.at);
    final here = q.at;
    q.shuffle(true);
    expect((q.at, q.pos), (here, 0));
  });

  test('an item reads what the PC sends', () {
    final i = QueueItem.from({'id': 'v', 'file': 3, 'title': 'Song', 'sub': 'Band', 'music': true, 'ready': true, 'art': 'v:3', 'length': 201.5, 'gone': false});
    expect((i.id, i.file, i.title, i.sub, i.music, i.ready, i.art, i.length, i.gone), ('v', 3, 'Song', 'Band', true, true, 'v:3', 201.5, false));
    expect(QueueItem.from(const {'id': 'v'}).file, -1);
  });
}
