import 'package:psitta/domain/time/day_start.dart';
import 'package:test/test.dart';

void main() {
  test('parses only valid HH:MM values', () {
    expect(DayStart.tryParse('04:00'), DayStart.defaultValue);
    expect(DayStart.tryParse('23:59'), const DayStart(hour: 23, minute: 59));
    for (final invalid in [null, '', '4:00', '24:00', '12:60', '12-00']) {
      expect(DayStart.tryParse(invalid), isNull, reason: '$invalid');
    }
    expect(const DayStart(hour: 6, minute: 5).format(), '06:05');
  });

  test('dates activity before the start on the previous day', () {
    const start = DayStart(hour: 4, minute: 30);
    expect(start.dateOf(DateTime(2026, 3, 1, 4, 29)), DateTime(2026, 2, 28));
    expect(start.dateOf(DateTime(2026, 3, 1, 4, 30)), DateTime(2026, 3, 1));
    expect(start.rangeOf(DateTime(2026, 3, 1, 1)), (
      start: DateTime(2026, 2, 28, 4, 30),
      end: DateTime(2026, 3, 1, 4, 30),
    ));
  });
}
