// Several PCs on one phone ("Your PCs"): the list, the current one, and a phone from before (one `tmsp.pc`) moved over.
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/deck/store.dart';

SavedPc pcNamed(String agent, int port) =>
    SavedPc(agentId: agent, homeId: 'h', name: 'PC $agent', hosts: ['192.168.1.2'], port: port, token: 't-$agent');

void main() {
  test('a phone paired with one PC before keeps it, as the current one of a list', () async {
    FlutterSecureStorage.setMockInitialValues({'tmsp.pc': jsonEncode(pcNamed('pc-a', 47295).toJson())});
    final store = DeckStore();
    final pcs = await store.pcs();
    expect(pcs.map((p) => p.agentId), ['pc-a']);
    expect(pcs.single.token, 't-pc-a');
    expect(await store.current(), 'pc-a');
    // moved, not copied: the second read comes from the list
    expect((await store.pcs()).single.agentId, 'pc-a');
  });

  test('several PCs, the current one, and a port that moved', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = DeckStore();
    expect(await store.pcs(), isEmpty);
    await store.savePcs([pcNamed('pc-a', 47295), pcNamed('pc-b', 47295)]);
    await store.setCurrent('pc-b');
    final pcs = await store.pcs();
    expect(pcs.map((p) => p.name), ['PC pc-a', 'PC pc-b']);
    expect(await store.current(), 'pc-b');
    expect(pcs.last.copyWith(port: 47296).port, 47296);
    await store.setCurrent(null);
    expect(await store.current(), isNull);
  });

  test("each PC's picture and colour are kept, and a PC from before has none", () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = DeckStore();
    await store.savePcs([pcNamed('pc-a', 47295).copyWith(icon: 'tv', color: 'coral'), pcNamed('pc-b', 47295)]);
    final pcs = await store.pcs();
    expect([pcs.first.icon, pcs.first.color], ['tv', 'coral']);
    expect([pcs.last.icon, pcs.last.color], ['', '']);
    expect(pcs.last.toJson().containsKey('icon'), isFalse);
  });
}
