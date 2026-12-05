import 'package:psitta/application/controllers/daily_streak_controller.dart';
import 'package:psitta/infrastructure/persistence/repositories/app_setting_repository.dart';
import 'package:test/test.dart';

import '../../infrastructure/persistence/support/persistence_test_database.dart';

void main() {
  late PersistenceTestDatabase testDatabase;
  late AppSettingRepository settings;
  late DailyStreakController streak;

  setUp(() async {
    testDatabase = await PersistenceTestDatabase.create();
    settings = AppSettingRepository(testDatabase.database);
    streak = DailyStreakController(settings);
  });

  tearDown(() => testDatabase.dispose());

  test('counts local civil days and resets after a skipped day', () async {
    await settings.set(AppSettingRepository.dayStartKey, '00:00');
    await streak.recordActivity(DateTime(2026, 11, 1, 23));
    await streak.recordActivity(DateTime(2026, 11, 2, 1));
    expect(await streak.getCurrent(DateTime(2026, 11, 2, 12)), 2);
    expect(await streak.getCurrent(DateTime(2026, 11, 3, 12)), 2);
    expect(await streak.getCurrent(DateTime(2026, 11, 4, 12)), 0);
    await streak.recordActivity(DateTime(2026, 11, 4, 13));
    expect(await streak.getCurrent(DateTime(2026, 11, 4, 14)), 1);
  });

  test('repeated activity on the same local date does not increment', () async {
    await streak.recordActivity(DateTime(2026, 11, 1, 9));
    await streak.recordActivity(DateTime(2026, 11, 1, 21));
    expect(await streak.getCurrent(DateTime(2026, 11, 1, 22)), 1);
  });

  test('reports activity today separately from a still-valid streak', () async {
    await streak.recordActivity(DateTime(2026, 11, 1, 9));

    expect(await streak.getStatus(DateTime(2026, 11, 1, 10)), (
      count: 1,
      activityToday: true,
    ));
    expect(await streak.getStatus(DateTime(2026, 11, 2, 8)), (
      count: 1,
      activityToday: false,
    ));
    expect(await streak.getStatus(DateTime(2026, 11, 3, 8)), (
      count: 0,
      activityToday: false,
    ));
  });

  test('activity before the day start counts for the previous day', () async {
    await streak.recordActivity(DateTime(2026, 11, 1, 21));
    await streak.recordActivity(DateTime(2026, 11, 2, 3, 59));
    expect(await streak.getStatus(DateTime(2026, 11, 2, 3, 59)), (
      count: 1,
      activityToday: true,
    ));
    await streak.recordActivity(DateTime(2026, 11, 2, 4));
    expect(await streak.getCurrent(DateTime(2026, 11, 2, 12)), 2);
    // Without activity on the 3rd's learning day, the streak ends at 4:00 on the 4th.
    expect(await streak.getCurrent(DateTime(2026, 11, 4, 3, 59)), 2);
    expect(await streak.getCurrent(DateTime(2026, 11, 4, 4)), 0);
  });

  test('changing the day start keeps the recorded streak', () async {
    await streak.recordActivity(DateTime(2026, 11, 1, 12));
    await streak.recordActivity(DateTime(2026, 11, 2, 12));
    await settings.set(AppSettingRepository.dayStartKey, '06:30');
    expect(await streak.getCurrent(DateTime(2026, 11, 2, 13)), 2);
  });
}
