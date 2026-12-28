import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/volume_change.dart';

void main() {
  test('a gain, in kg and percent', () {
    final c = volumeChange(2070, 3230);
    expect(c.kg, 1160);
    expect(c.percent, 56);
  });

  test('a loss', () {
    final c = volumeChange(400, 300);
    expect(c.kg, -100);
    expect(c.percent, -25);
  });

  test('no percentage when the older volume is 0', () {
    expect(volumeChange(0, 500).percent, null);
    expect(volumeChange(0, 500).kg, 500);
    expect(volumeChange(0, 0).percent, null);
  });

  test('bars are scaled to the larger volume', () {
    expect(volumeBars(2000, 4000), (older: 0.5, newer: 1.0));
    expect(volumeBars(400, 100), (older: 1.0, newer: 0.25));
    expect(volumeBars(0, 0), (older: 0.0, newer: 0.0));
  });
}
