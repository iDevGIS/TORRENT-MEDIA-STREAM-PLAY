import 'package:flutter_test/flutter_test.dart';
import 'package:tmspdeck/core/sub_style.dart';

void main() {
  test('a style survives the store and broken values fall back', () {
    const s = SubStyle(font: 'Sora', size: 1.4, color: '#FFE14D', bold: true, back: 'box', backOpacity: .7, lift: 12);
    final back = SubStyle.fromJson(s.toJson());
    expect(back.same(s), isTrue);
    final bad = SubStyle.fromJson({'size': 9, 'color': 'red', 'back': 'neon', 'lift': -3});
    expect(bad.size, 2.5);
    expect(bad.color, '#FFFFFF');
    expect(bad.back, 'none');
    expect(bad.lift, 0);
    expect(SubStyle.fromJson('not json').same(const SubStyle()), isTrue);
  });

  test('presets keep one per name, the last saved', () {
    final json = SubPreset.listJson([const SubPreset('Mine', SubStyle()), SubPreset('Mine', const SubStyle(size: 2)), const SubPreset(' ', SubStyle())]);
    final ps = SubPreset.listFrom(json);
    expect(ps.map((p) => p.name), ['Mine']);
    expect(ps.single.style.size, 2);
    expect(SubStyle.presets.first.$1, 'default');
  });
}
