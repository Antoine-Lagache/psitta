import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psitta/domain/learning_bank/session_profile.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_profile_repository.dart';
import 'package:psitta/infrastructure/persistence/database/migration_registry.dart';
import 'package:psitta/infrastructure/persistence/database/psitta_sqlite_open_factory.dart';
import 'package:psitta/infrastructure/persistence/release/release_content_importer.dart';
import 'package:psitta/infrastructure/persistence/release/release_content_migration.dart';
import 'package:psitta/infrastructure/persistence/repositories/database_backup_repository.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

import 'support/persistence_test_database.dart';

/// Shared so the packaged corpus is decoded and validated only once.
final _importer = ReleaseContentImporter(loadAsset: (p) => File(p).readAsBytes());

ReleaseContentMigration _migration(sqlite.SqliteDatabase db) =>
    ReleaseContentMigration(db, importer: _importer);

/// Legacy IDs used by the learner fixture (exercise 1302 is the first group
/// with several sentences). The 0.1 importer inserted words,
/// then sentence groups; 0.2 appended the kana.
const _word = 5;
const _sentenceExercise = 1302;
const _firstKana = 2678;

/// A copy of a committed schema fixture: `v1` is a 0.1 database with its
/// corpus, `v2` a 0.2 database with the corpus and the kana. Neither holds
/// learner data.
Future<(Directory, sqlite.SqliteDatabase)> _openCopy(String fixture) async {
  final directory = await Directory.systemTemp.createTemp('psitta_v03_migration_');
  final path = '${directory.path}/psitta.db';
  await File('assets/database/history/$fixture.db').copy(path);
  final db = sqlite.SqliteDatabase.withFactory(PsittaSqliteOpenFactory(path: path));
  await db.initialize();
  return (directory, db);
}

/// Learner activity on a word, a sentence group and a kana, with an
/// unfinished session.
Future<int> _addV02LearnerData(sqlite.SqliteDatabase db) async {
  final instance =
      (await db.get(
            '''
            SELECT si.id FROM sentence_exercise se
            JOIN sentence_instance si ON si.sentence_group_id = se.sentence_group_id
            WHERE se.exercise_id = ? ORDER BY si.id LIMIT 1 OFFSET 1
            ''',
            [_sentenceExercise],
          ))['id']
          as int;
  await db.writeTransaction((tx) async {
    await tx.execute(
      '''
      UPDATE srs_state SET state = 2, step = NULL, stability = 12.5, difficulty = 4.25,
        due = 1900000000000000, last_review = 1800000000000000
      WHERE exercise_id = ?
      ''',
      [_word],
    );
    await tx.execute('UPDATE srs_state SET due = 555 WHERE exercise_id = ?', [
      _firstKana,
    ]);
    await tx.execute(
      '''
      INSERT INTO exercise_history (id, exercise_id, sentence_instance_id, grade, answered_at, status)
      VALUES (40, ?, NULL, 3, '2026-11-20T10:00:00.000Z', 2),
             (41, ?, ?, 2, '2026-11-20T10:01:00.000Z', 1)
      ''',
      [_word, _sentenceExercise, instance],
    );
    await tx.execute(
      '''
      UPDATE sentence_state SET shown_count = 4, accumulated_score = 1.5, is_in_learning = 1
      WHERE sentence_instance_id = ?
      ''',
      [instance],
    );
    await tx.execute('''
      INSERT INTO session_result (id, session_type_index, number_unique_exercises_completed,
        total_time_spent_microseconds, started_at, end_at)
      VALUES (6, 0, 12, 300000000, '2026-11-19T09:00:00.000Z', '2026-11-19T09:05:00.000Z'),
             (7, 1, 1, 1000, '2026-11-20T10:00:00.000Z', NULL)
      ''');
    await tx.execute('''
      INSERT INTO session_result_status_count (id_session_result, status_index, number_exercise_completed)
      VALUES (6, 2, 12)
      ''');
    await tx.execute(
      '''
      INSERT INTO active_session_exercise (session_result_id, exercise_id, status_index, training_count)
      VALUES (7, ?, 1, 2)
      ''',
      [_sentenceExercise],
    );
    await tx.execute(
      "INSERT INTO app_setting (key, value) VALUES ('sessions.words.new_count', '9'), "
      "('sessions.characters.enabled', 'false'), ('sessions.reviews.max_count', '9999')",
    );
  });
  return instance;
}

Future<String> _legacyFront(sqlite.SqliteDatabase db, int instanceId) async =>
    (await db.get(
          '''
          SELECT fv.text_value FROM sentence_instance si
          JOIN field_value fv ON fv.content_id = si.content_id
          JOIN field_definition fd ON fd.id = fv.field_definition_id AND fd.side = 'front'
          WHERE si.id = ?
          ''',
          [instanceId],
        ))['text_value']
        as String;

/// The local progress row of the v0.3 exercise with [exerciseId].
Future<int> _progressOf(sqlite.SqliteDatabase db, int exerciseId) async =>
    (await db.get(
          '''
          SELECT p.id FROM exercise_progress p
          JOIN bank_change c ON c.commit_uid = p.active_commit_uid
            AND c.change_id = p.active_change_id
          WHERE c.change_type = 'add exercise'
            AND json_extract(c.payload_json, '\$.exercise_id') = ?
          ''',
          [exerciseId],
        ))['id']
        as int;

Future<List<String>> _legacyTables(sqlite.SqliteDatabase db) async => [
  for (final row in await db.getAll(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE 'legacy%'",
  ))
    row['name'] as String,
];

void main() {
  late Directory directory;
  late sqlite.SqliteDatabase db;

  setUp(() async => (directory, db) = await _openCopy('v2'));
  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });

  test('a 0.2 learner keeps FSRS, history, sentence progress and sessions', () async {
    final instance = await _addV02LearnerData(db);
    final instanceFront = await _legacyFront(db, instance);

    await createMigrationRunner().migrate(db);
    expect(await _migration(db).migrateIfNeeded(), isTrue);

    expect(await _legacyTables(db), isEmpty);
    expect((await db.get('PRAGMA user_version'))['user_version'], 3);
    expect(await db.getAll('PRAGMA foreign_key_check'), isEmpty);
    expect((await db.get('PRAGMA integrity_check')).values.single, 'ok');
    expect((await db.get('SELECT COUNT(*) AS n FROM srs_state'))['n'], 2986);

    final wordProgress = await _progressOf(db, _word);
    expect(
      await db.get('SELECT * FROM srs_state WHERE exercise_progress_id = ?', [
        wordProgress,
      ]),
      {
        'exercise_progress_id': wordProgress,
        'state': 2,
        'step': null,
        'stability': 12.5,
        'difficulty': 4.25,
        'due': 1900000000000000,
        'last_review': 1800000000000000,
      },
    );
    final kanaProgress = await _progressOf(db, _firstKana);
    expect(
      (await db.get('SELECT due FROM srs_state WHERE exercise_progress_id = ?', [
        kanaProgress,
      ]))['due'],
      555,
    );

    final sentenceProgress = await _progressOf(db, _sentenceExercise);
    final history = await db.getAll('SELECT * FROM exercise_history ORDER BY id');
    expect(history, hasLength(2));
    expect(history.first, containsPair('exercise_progress_id', wordProgress));
    expect(history.first, containsPair('sentence_change_id', null));
    expect(history.first, containsPair('answered_at', '2026-11-20T10:00:00.000Z'));
    final sentenceAnswer = history.last;
    expect(sentenceAnswer['id'], 41);
    expect(sentenceAnswer['exercise_progress_id'], sentenceProgress);
    expect(sentenceAnswer['grade'], 2);
    expect(sentenceAnswer['status'], 1);
    final sentenceChange = await db.get(
      'SELECT payload_json FROM bank_change WHERE commit_uid = ? AND change_id = ?',
      [sentenceAnswer['sentence_commit_uid'], sentenceAnswer['sentence_change_id']],
    );
    final sentencePayload = jsonDecode(sentenceChange['payload_json'] as String) as Map;
    final content = await db.get(
      "SELECT payload_json FROM bank_change WHERE change_type = 'add content' "
      "AND json_extract(payload_json, '\$.content_id') = ?",
      [sentencePayload['content_id']],
    );
    final fields =
        (jsonDecode(content['payload_json'] as String) as Map)['fields'] as List;
    expect(fields.first['text_value'], instanceFront);

    expect(
      await db.getAll(
        'SELECT * FROM sentence_instance_progress WHERE exercise_progress_id = ? '
        'AND sentence_id = ?',
        [sentenceProgress, sentencePayload['sentence_id']],
      ),
      [
        {
          'exercise_progress_id': sentenceProgress,
          'sentence_id': sentencePayload['sentence_id'],
          'shown_count': 4,
          'accumulated_score': 1.5,
          'is_in_learning': 1,
        },
      ],
    );

    final bank = await db.get('SELECT id, head_commit_uid FROM learning_bank');
    // The migrated settings live in a local draft whose parent is the root.
    final head = await db.get('SELECT * FROM bank_commit WHERE uid = ?', [
      bank['head_commit_uid'],
    ]);
    expect(head['is_frozen'], 0);
    final root = head['parent_uid'];
    expect(sentenceAnswer['sentence_commit_uid'], root);
    final sessions = await db.getAll('SELECT * FROM session_result ORDER BY id');
    expect(sessions.map((row) => row['id']), [6, 7]);
    expect(sessions.first['total_time_spent_microseconds'], 300000000);
    expect(sessions.last['end_at'], isNull);
    expect(sessions.every((row) => row['learning_bank_id'] == bank['id']), isTrue);
    expect(sessions.every((row) => row['bank_commit_uid'] == root), isTrue);
    expect(await db.getAll('SELECT * FROM session_result_status_count'), [
      {'id_session_result': 6, 'status_index': 2, 'number_exercise_completed': 12},
    ]);
    expect(await db.getAll('SELECT * FROM active_session_exercise'), [
      {
        'session_result_id': 7,
        'exercise_progress_id': sentenceProgress,
        'status_index': 1,
        'training_count': 2,
      },
    ]);
    // Saved 0.2 values and 0.2 defaults move to the active Custom profile.
    expect(
      await db.getAll("SELECT key FROM app_setting WHERE key LIKE 'sessions.%'"),
      isEmpty,
    );
    final profiles = await SessionProfileRepository(db).getProfiles();
    expect(profiles.activeProfileId, SessionProfile.customId);
    expect(profiles.locallyModifiedIds, {SessionProfile.customId});
    expect(
      profiles.active.values,
      const SessionProfileValues(
        newCounts: {'character': 5, 'word': 9, 'sentence': 3},
        // 9999 meant "no limit" before the v2 review setting.
        maxReviewCount: -1,
        hiddenExerciseTypes: {'character'},
      ),
    );

    // The runtime write paths now match the schema.
    await db.execute(
      "INSERT INTO exercise_history (exercise_progress_id, grade, answered_at, status) "
      "VALUES (?, 3, '2026-12-03T00:00:00.000Z', 2)",
      [wordProgress],
    );
    expect(await _migration(db).migrateIfNeeded(), isFalse);
  });

  test('a 0.1 learner who skipped 0.2 receives fresh kana progress', () async {
    await db.close();
    await directory.delete(recursive: true);
    (directory, db) = await _openCopy('v1');
    await db.execute(
      "INSERT INTO exercise_history (id, exercise_id, grade, answered_at, status) "
      "VALUES (1, 3, 4, '2026-10-25T08:00:00.000Z', 2)",
    );
    await createMigrationRunner().migrate(db);
    expect(await _migration(db).migrateIfNeeded(), isTrue);

    expect(await _legacyTables(db), isEmpty);
    expect((await db.get('SELECT COUNT(*) AS n FROM srs_state'))['n'], 2986);
    final answer = await db.get('SELECT * FROM exercise_history');
    expect(answer['exercise_progress_id'], await _progressOf(db, 3));
    // V2 converted the 0.1 grade 4 to the FSRS rating Good.
    expect(answer['grade'], 3);
    final reviewed = await db.get(
      'SELECT last_review FROM srs_state WHERE exercise_progress_id = ?',
      [await _progressOf(db, 3)],
    );
    expect(reviewed['last_review'], isNotNull);
    final kana = await db.get(
      'SELECT last_review FROM srs_state WHERE exercise_progress_id = ?',
      [await _progressOf(db, _firstKana)],
    );
    expect(kana['last_review'], isNull);

    // A 0.1 learner never saved settings: Custom receives the 0.2 defaults.
    final profiles = await SessionProfileRepository(db).getProfiles();
    expect(profiles.activeProfileId, SessionProfile.customId);
    expect(profiles.active.values.newCounts, {'character': 5, 'word': 4, 'sentence': 3});
  });

  test('a content mismatch changes nothing and the migration can be retried', () async {
    await _addV02LearnerData(db);
    final frontId = (await db.get('''
          SELECT fv.id FROM word_exercise we
          JOIN field_value fv ON fv.content_id = we.content_id
          JOIN field_definition fd ON fd.id = fv.field_definition_id AND fd.side = 'front'
          WHERE we.exercise_id = 10
          '''))['id'];
    final original = (await db.get('SELECT text_value FROM field_value WHERE id = ?', [
      frontId,
    ]))['text_value'];
    await db.execute("UPDATE field_value SET text_value = '<div>?</div>' WHERE id = ?", [
      frontId,
    ]);
    await createMigrationRunner().migrate(db);

    await expectLater(
      _migration(db).migrateIfNeeded(),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', contains('exercise 10')),
      ),
    );
    expect(await _legacyTables(db), hasLength(16));
    expect(await db.getAll('SELECT * FROM learning_bank'), isEmpty);
    expect(await db.getAll('SELECT * FROM media'), isEmpty);
    expect(
      (await db.get('SELECT due FROM legacy_srs_state WHERE exercise_id = ?', [
        _word,
      ]))['due'],
      1900000000000000,
    );

    await db.execute('UPDATE legacy_field_value SET text_value = ? WHERE id = ?', [
      original,
      frontId,
    ]);
    expect(await _migration(db).migrateIfNeeded(), isTrue);
    expect(await _legacyTables(db), isEmpty);
    expect(
      (await db.get('SELECT due FROM srs_state WHERE exercise_progress_id = ?', [
        await _progressOf(db, _word),
      ]))['due'],
      1900000000000000,
    );
  });

  test('restoring a 0.2 backup migrates it before replacing the database', () async {
    await _addV02LearnerData(db);
    final backupFile = '${directory.path}/backup.db';
    await db.writeLock((tx) => tx.execute('VACUUM INTO ?', [backupFile]));

    final active = await PersistenceTestDatabase.create();
    try {
      expect(await _migration(active.database).migrateIfNeeded(), isTrue);
      final repository = DatabaseBackupRepository(
        active.database,
        migrationRunner: createMigrationRunner(),
        prepareContent: (backup) => _migration(backup).migrateIfNeeded(),
      );
      final bytes = await File(backupFile).readAsBytes();
      expect(await repository.inspectDatabaseBackup(bytes), 2);
      await expectLater(
        repository.restoreDatabaseBackup(bytes, allowMigration: false),
        throwsStateError,
      );
      await repository.restoreDatabaseBackup(bytes, allowMigration: true);

      final restored = active.database;
      expect(await _legacyTables(restored), isEmpty);
      expect(await restored.getAll('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await restored.get('SELECT due FROM srs_state WHERE exercise_progress_id = ?', [
          await _progressOf(restored, _word),
        ]))['due'],
        1900000000000000,
      );
      expect(await active.countRows('exercise_history'), 2);
      expect(await active.countRows('learning_bank'), 1);
      // The unfinished session, sentence progress and settings come back too.
      expect(
        (await restored.getAll(
          'SELECT id FROM session_result WHERE end_at IS NULL',
        )).map((row) => row['id']),
        [7],
      );
      expect(await active.countRows('active_session_exercise'), 1);
      expect(
        (await restored.get(
          'SELECT SUM(shown_count) AS n FROM sentence_instance_progress',
        ))['n'],
        4,
      );
      final profiles = await SessionProfileRepository(restored).getProfiles();
      expect(profiles.activeProfileId, SessionProfile.customId);
      expect(profiles.active.values.newCounts['word'], 9);
      expect(profiles.active.values.hiddenExerciseTypes, {'character'});
    } finally {
      await active.dispose();
    }
  });

  test('restoring a 0.1 database file migrates it through every version', () async {
    await db.close();
    await directory.delete(recursive: true);
    (directory, db) = await _openCopy('v1');
    await db.execute(
      "INSERT INTO exercise_history (id, exercise_id, grade, answered_at, status) "
      "VALUES (1, 3, 4, '2026-10-25T08:00:00.000Z', 2)",
    );
    final backupFile = '${directory.path}/backup.db';
    await db.writeLock((tx) => tx.execute('VACUUM INTO ?', [backupFile]));

    final active = await PersistenceTestDatabase.create();
    try {
      expect(await _migration(active.database).migrateIfNeeded(), isTrue);
      final repository = DatabaseBackupRepository(
        active.database,
        migrationRunner: createMigrationRunner(),
        prepareContent: (backup) => _migration(backup).migrateIfNeeded(),
      );
      final bytes = await File(backupFile).readAsBytes();
      expect(await repository.inspectDatabaseBackup(bytes), 1);
      await repository.restoreDatabaseBackup(bytes, allowMigration: true);

      final restored = active.database;
      expect(await _legacyTables(restored), isEmpty);
      expect(await restored.getAll('PRAGMA foreign_key_check'), isEmpty);
      expect(await active.countRows('srs_state'), 2986);
      final answer = await restored.get('SELECT * FROM exercise_history');
      expect(answer['exercise_progress_id'], await _progressOf(restored, 3));
      expect(answer['grade'], 3);
    } finally {
      await active.dispose();
    }
  });
}
