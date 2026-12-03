import 'package:psitta/infrastructure/persistence/database/migration_registry.dart';
import 'package:psitta/infrastructure/persistence/database/migration_runner.dart';
import 'package:psitta/infrastructure/persistence/database/migrations/database_migration.dart';
import 'package:psitta/infrastructure/persistence/database/migrations/v1_initial_schema.dart';
import 'package:psitta/infrastructure/persistence/database/migrations/v2_schema.dart';
import 'package:psitta/infrastructure/persistence/database/migrations/v3_learning_banks_schema.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;
import 'package:test/test.dart';

import 'support/persistence_test_database.dart';

void main() {
  late PersistenceTestDatabase testDatabase;
  late sqlite.SqliteDatabase database;

  setUp(() async {
    testDatabase = await PersistenceTestDatabase.create(migrate: false);
    database = testDatabase.database;
  });

  tearDown(() => testDatabase.dispose());

  group('MigrationRunner', () {
    test('creates the complete current schema and records its version', () async {
      await createMigrationRunner().migrate(database);

      final version = await database.get('PRAGMA user_version;');
      final tableRows = await database.readTransaction(
        (transaction) => transaction.getAll('''
          SELECT name
          FROM sqlite_master
          WHERE type = 'table'
            AND name NOT LIKE 'sqlite_%'
          ORDER BY name
          '''),
      );

      expect(version['user_version'], 3);
      expect(
        tableRows.map((row) => row['name']),
        orderedEquals([
          'active_session_exercise',
          'app_setting',
          'bank_change',
          'bank_commit',
          'exercise_history',
          'exercise_progress',
          'learning_bank',
          'media',
          'sentence_instance_progress',
          'session_result',
          'session_result_status_count',
          'srs_state',
        ]),
      );
    });

    test('matches the documented v0.3 target schema exactly', () async {
      await createMigrationRunner().migrate(database);
      final target = await PersistenceTestDatabase.createTarget();
      try {
        expect(await _schema(database), await _schema(target.database));
      } finally {
        await target.dispose();
      }
    });

    test('keeps 0.2 learner data under the legacy prefix for content migration', () async {
      await MigrationRunner(
        migrations: [V1InitialSchema(), V2Schema()],
      ).migrate(database);
      await database.execute("INSERT INTO exercise (id, type) VALUES (1, 'word')");
      await createMigrationRunner().migrate(database);

      final legacy = await database.getAll(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE 'legacy\\_%' ESCAPE '\\' ORDER BY name",
      );
      expect(
        legacy.map((row) => row['name']),
        unorderedEquals(V3LearningBanksSchema.legacyTables.map((t) => 'legacy_$t')),
      );
      expect(await testDatabase.countRows('legacy_exercise'), 1);
      expect(await database.getAll('PRAGMA foreign_key_check'), isEmpty);
    });

    test('v3 stores bank rules outside SQL constraints', () async {
      await createMigrationRunner().migrate(database);
      await database.execute(
        "INSERT INTO bank_commit (uid, parent_uid) VALUES ('root', NULL)",
      );
      await database.execute('''
        INSERT INTO bank_change (
          commit_uid, change_id, change_type, payload_json
        ) VALUES
          ('root', 0, 'add', 'not-json'),
          ('root', 1, 'add', 'not-json'),
          ('root', 2, 'add', '{"entity":{"type":"exercise","id":"e1"}}'),
          ('root', 3, 'update', '{"entity":{"type":"exercise","id":"e1"}}')
        ''');
      expect(await testDatabase.countRows('bank_change'), 4);
      expect(await database.getAll('PRAGMA foreign_key_check'), isEmpty);
      final sqlRows = await database.getAll('''
        SELECT name, sql
        FROM sqlite_master
        WHERE name IN ('bank_commit', 'bank_change')
          OR (type = 'index' AND tbl_name = 'bank_change')
          OR (type = 'trigger' AND tbl_name IN ('bank_commit', 'bank_change'))
        ''');
      final schemaSql = sqlRows.map((row) => row['sql'] ?? '').join(' ').toUpperCase();
      expect(schemaSql, isNot(contains('CHECK')));
      expect(schemaSql, isNot(contains('BANK_CHANGE_ENTITY_PER_COMMIT')));
      expect(schemaSql, isNot(contains('FROZEN_')));
    });

    test('preserves schema and data after reopening the connection', () async {
      await createMigrationRunner().migrate(database);
      await database.execute("INSERT INTO app_setting (key, value) VALUES ('k', 'v')");

      await testDatabase.reopen();
      database = testDatabase.database;

      final version = await database.get('PRAGMA user_version;');
      final contentRows = await database.get('SELECT COUNT(*) AS count FROM app_setting');
      final foreignKeys = await database.get('PRAGMA foreign_keys;');

      expect(version['user_version'], 3);
      expect(contentRows['count'], 1);
      expect(foreignKeys['foreign_keys'], 1);
    });

    test('sorts pending migrations and does not reapply them', () async {
      final appliedVersions = <int>[];
      final runner = MigrationRunner(
        migrations: [
          _RecordingMigration(version: 2, appliedVersions: appliedVersions),
          _RecordingMigration(version: 1, appliedVersions: appliedVersions),
        ],
      );

      await runner.migrate(database);
      await runner.migrate(database);

      final version = await database.get('PRAGMA user_version;');
      expect(appliedVersions, [1, 2]);
      expect(version['user_version'], 2);
    });

    test('rolls back a failed migration and its version update', () async {
      final runner = MigrationRunner(migrations: [_FailingMigration()]);

      await expectLater(runner.migrate(database), throwsA(isA<StateError>()));

      final version = await database.get('PRAGMA user_version;');
      final tableRows = await database.readTransaction(
        (transaction) => transaction.getAll('''
          SELECT name
          FROM sqlite_master
          WHERE type = 'table' AND name = 'should_be_rolled_back'
          '''),
      );
      expect(version['user_version'], 0);
      expect(tableRows, isEmpty);
    });
  });
}

final class _RecordingMigration implements DatabaseMigration {
  @override
  final int version;

  final List<int> appliedVersions;

  _RecordingMigration({required this.version, required this.appliedVersions});

  @override
  Future<void> migrate(sqlite.SqliteWriteContext database) async {
    appliedVersions.add(version);
    await database.execute('CREATE TABLE migration_$version (id INTEGER PRIMARY KEY)');
  }
}

final class _FailingMigration implements DatabaseMigration {
  @override
  int get version => 1;

  @override
  Future<void> migrate(sqlite.SqliteWriteContext database) async {
    await database.execute('CREATE TABLE should_be_rolled_back (id INTEGER PRIMARY KEY)');
    throw StateError('Migration failed');
  }
}

/// Structural description of every table: columns, keys, indexes and CHECK
/// constraints (PRAGMA table_info does not report the latter).
Future<Map<String, Object>> _schema(sqlite.SqliteDatabase database) async {
  final tables = await database.getAll(
    "SELECT name, sql FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );
  return {
    for (final row in tables)
      row['name'] as String: [
        [
          for (final check in RegExp(
            r'CHECK\s*\(([^()]*)\)',
          ).allMatches(row['sql'] as String))
            check.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim(),
        ],
        await database.getAll('PRAGMA table_info(${row['name']})'),
        await database.getAll('PRAGMA foreign_key_list(${row['name']})'),
        [
          for (final index in await database.getAll('PRAGMA index_list(${row['name']})'))
            {
              'unique': index['unique'],
              'origin': index['origin'],
              'columns': [
                for (final column in await database.getAll(
                  'PRAGMA index_info(${index['name']})',
                ))
                  column['name'],
              ],
            },
        ],
      ],
  };
}
