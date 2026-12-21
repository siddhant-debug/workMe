import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/format.dart';
import 'package:tracker/logic/suggestion.dart';

void main() {
  test('whole kilos have no decimal, half steps keep it', () {
    expect(fmtKg(60), '60');
    expect(fmtKg(62.5), '62.5');
  });

  test('sets at one weight show the weight once', () {
    expect(
      fmtSets(const [SetLog(60, 8), SetLog(60, 8), SetLog(60, 7)]),
      '60 × 8, 8, 7',
    );
  });

  test('a new weight starts a new group', () {
    expect(
      fmtSets(const [SetLog(60, 10), SetLog(62.5, 8), SetLog(62.5, 7)]),
      '60 × 10, 62.5 × 8, 7',
    );
  });

  test('bodyweight sets read BW, extra weight reads +kg', () {
    expect(fmtLoad(0, bodyweight: true), 'BW');
    expect(fmtLoad(10, bodyweight: true), '+10 kg');
    expect(fmtLoad(0), '0 kg');
    expect(
      fmtSets(const [
        SetLog(0, 10),
        SetLog(0, 9),
        SetLog(5, 8),
      ], bodyweight: true),
      'BW × 10, 9, +5 × 8',
    );
  });

  test('thousands get a comma', () {
    expect(fmtThousands(12480), '12,480');
    expect(fmtThousands(980), '980');
    expect(fmtThousands(1320.5), '1,321');
  });

  test('day and date', () {
    expect(fmtDayDate(DateTime(2026, 12, 16)), 'Wed 16 Dec');
    expect(fmtDayDate(DateTime(2026, 1, 5)), 'Mon 5 Jan');
  });
}
