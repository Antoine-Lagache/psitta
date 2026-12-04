/// Local time at which a learning day begins.
///
/// Activity before this time counts for the previous calendar date, so a
/// session finished after midnight still belongs to the evening's day.
final class DayStart {
  static const defaultValue = DayStart(hour: 4, minute: 0);

  final int hour;
  final int minute;

  const DayStart({required this.hour, required this.minute})
    : assert(hour >= 0 && hour < 24),
      assert(minute >= 0 && minute < 60);

  /// Parses the stored `HH:MM` form; returns null for any other value.
  static DayStart? tryParse(String? value) {
    final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(value ?? '');
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) return null;
    return DayStart(hour: hour, minute: minute);
  }

  String format() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// The calendar date of the learning day containing [local], at midnight.
  DateTime dateOf(DateTime local) {
    final date = DateTime(local.year, local.month, local.day);
    final beforeStart =
        local.hour < hour || (local.hour == hour && local.minute < minute);
    return beforeStart ? DateTime(date.year, date.month, date.day - 1) : date;
  }

  /// Local start and end instants of the learning day containing [local].
  ({DateTime start, DateTime end}) rangeOf(DateTime local) {
    final date = dateOf(local);
    return (
      start: DateTime(date.year, date.month, date.day, hour, minute),
      end: DateTime(date.year, date.month, date.day + 1, hour, minute),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DayStart && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}
