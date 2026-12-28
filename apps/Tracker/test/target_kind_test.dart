import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/format.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/logic/target_kind.dart';

void main() {
  void row(
    String name,
    List<SetLog> last,
    Target? target,
    TargetKind kind,
    String hint,
  ) {
    test(name, () {
      expect(targetKind(last, target), kind);
      expect(targetHint(last, target), hint);
    });
  }

  row(
    'same weight and reps as the best set is a repeat',
    const [SetLog(12.5, 10), SetLog(15, 10), SetLog(15, 10), SetLog(15, 8)],
    const Target(15, 10),
    TargetKind.match,
    'repeat',
  );
  row(
    'more reps at the best weight',
    const [SetLog(35, 12), SetLog(40, 8), SetLog(40, 6), SetLog(30, 7)],
    const Target(40, 10),
    TargetKind.beat,
    '+2 reps',
  );
  row(
    'a heavier target shows the weight, even with fewer reps',
    const [SetLog(50, 10), SetLog(50, 10), SetLog(50, 10)],
    const Target(52.5, 8),
    TargetKind.beat,
    '+2.5 kg',
  );
  row(
    'the best set counts, not the last one',
    const [SetLog(60, 12), SetLog(60, 8)],
    const Target(60, 10),
    TargetKind.match,
    'repeat',
  );
  row(
    'nothing before and no target',
    const [],
    null,
    TargetKind.fresh,
    'set a baseline',
  );
  row(
    'one rep more is singular',
    const [SetLog(25, 9)],
    const Target(25, 10),
    TargetKind.beat,
    '+1 rep',
  );
  row(
    'a lighter target is not a beat',
    const [SetLog(60, 6)],
    const Target(55, 10),
    TargetKind.match,
    'repeat',
  );
  row(
    'sets before but no target is fresh',
    const [SetLog(60, 8)],
    null,
    TargetKind.fresh,
    'set a baseline',
  );
  row(
    'a target with nothing before is fresh',
    const [],
    const Target(60, 10),
    TargetKind.fresh,
    'set a baseline',
  );
  row(
    'a weight step has no rounding noise',
    const [SetLog(0.1, 10)],
    const Target(0.3, 8),
    TargetKind.beat,
    '+0.2 kg',
  );

  test('the target is hit by the same weight with enough reps', () {
    const target = Target(40, 10);
    expect(targetHit(target, const [SetLog(40, 10)]), isTrue);
    expect(targetHit(target, const [SetLog(40, 11)]), isTrue);
    expect(targetHit(target, const [SetLog(40, 9)]), isFalse);
  });

  test('a heavier set hits the target with any reps, a lighter one never', () {
    const target = Target(40, 10);
    expect(targetHit(target, const [SetLog(42.5, 1)]), isTrue);
    expect(targetHit(target, const [SetLog(37.5, 20)]), isFalse);
  });

  test('one set is enough, no sets is not', () {
    const target = Target(40, 10);
    expect(targetHit(target, const [SetLog(20, 5), SetLog(40, 10)]), isTrue);
    expect(targetHit(target, const []), isFalse);
  });

  test('one set reads weight×reps', () {
    expect(fmtSet(const SetLog(12.5, 10)), '12.5×10');
    expect(fmtSet(const SetLog(60, 8)), '60×8');
    expect(fmtSet(const SetLog(0, 8), bodyweight: true), 'BW×8');
    expect(fmtSet(const SetLog(10, 8), bodyweight: true), '+10×8');
    expect(fmtSet(const SetLog(0, 8)), '0×8');
  });
}
