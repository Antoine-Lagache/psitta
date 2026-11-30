import 'package:psitta/infrastructure/persistence/dao/app_setting_dao.dart';
import 'package:test/test.dart';

import 'support/persistence_test_database.dart';

void main() {
  late PersistenceTestDatabase testDatabase;
  late AppSettingDao dao;

  setUp(() async {
    testDatabase = await PersistenceTestDatabase.create();
    dao = AppSettingDao();
  });

  tearDown(() => testDatabase.dispose());

  test('reads, inserts, updates, and atomically writes key-value settings', () async {
    expect(
      await testDatabase.database.readTransaction((tx) => dao.get(tx, 'missing')),
      isNull,
    );
    await testDatabase.database.writeTransaction((tx) => dao.set(tx, 'theme', 'dark'));
    expect(
      await testDatabase.database.readTransaction((tx) => dao.get(tx, 'theme')),
      'dark',
    );
    await testDatabase.database.writeTransaction((tx) => dao.set(tx, 'theme', 'light'));
    await testDatabase.database.writeTransaction(
      (tx) => dao.setAll(tx, {'streak': '4', 'timezone': '+540'}),
    );
    expect(
      await testDatabase.database.readTransaction((tx) => dao.get(tx, 'theme')),
      'light',
    );
    expect(
      await testDatabase.database.readTransaction((tx) => dao.get(tx, 'streak')),
      '4',
    );
    expect(
      await testDatabase.database.readTransaction((tx) => dao.get(tx, 'timezone')),
      '+540',
    );
  });
}
