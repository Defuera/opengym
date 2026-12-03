import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/data/health_tracker_source.dart';

void main() {
  DateTime t(int h, [int m = 0]) => DateTime(2026, 12, 1, h, m);

  test('one window per workout, oldest first', () {
    expect(heartRateWindows(<(DateTime, DateTime)>[(t(18), t(19)), (t(8), t(9))]),
        <(DateTime, DateTime)>[(t(8), t(9)), (t(18), t(19))]);
  });

  test('overlapping workouts are joined', () {
    expect(heartRateWindows(<(DateTime, DateTime)>[(t(8), t(9)), (t(8, 30), t(10))]),
        <(DateTime, DateTime)>[(t(8), t(10))]);
  });

  test('a long workout is cut and an empty one is dropped', () {
    expect(heartRateWindows(<(DateTime, DateTime)>[(t(1), t(23)), (t(5), t(5))]),
        <(DateTime, DateTime)>[(t(1), t(7))]);
  });

  test('no workouts, no windows', () {
    expect(heartRateWindows(const <(DateTime, DateTime)>[]), isEmpty);
  });
}
