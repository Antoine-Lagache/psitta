import 'package:sqlite_async/sqlite_async.dart' as sqlite;

import 'database_migration.dart';

/// Creates the Psitta 0.3 bank, media and progress schema.
///
/// Content now lives in bank changes, so the 0.2 content and progress tables
/// are renamed with a [legacyPrefix]. Their learner data is attached to the
/// 0.3 bank by `ReleaseContentMigration`, which needs the packaged corpus and
/// therefore runs after schema migrations. A database without learner data
/// has nothing to carry over: its legacy tables are dropped immediately.
///
/// Until Psitta 0.3 is released this migration may still be edited.
class V3LearningBanksSchema implements DatabaseMigration {
  static const legacyPrefix = 'legacy_';

  /// Legacy tables, children before the tables they reference.
  static const legacyTables = [
    'session_result_status_count',
    'active_session_exercise',
    'session_result',
    'exercise_history',
    'srs_state',
    'sentence_state',
    'word_exercise',
    'character_exercise',
    'sentence_exercise',
    'sentence_instance',
    'sentence_group',
    'field_value',
    'field_definition',
    'media',
    'content',
    'exercise',
  ];

  /// Legacy tables whose rows belong to the learner rather than the corpus.
  static const _learnerTables = [
    'exercise',
    'srs_state',
    'exercise_history',
    'sentence_state',
    'session_result',
    'active_session_exercise',
  ];

  @override
  int get version => 3;

  @override
  Future<void> migrate(sqlite.SqliteWriteContext database) async {
    for (final table in legacyTables) {
      await database.execute('ALTER TABLE $table RENAME TO $legacyPrefix$table');
    }
    await _createSchema(database);
    if (!await _hasLearnerData(database)) {
      for (final table in legacyTables) {
        await database.execute('DROP TABLE $legacyPrefix$table');
      }
    }
  }

  Future<bool> _hasLearnerData(sqlite.SqliteWriteContext database) async {
    for (final table in _learnerTables) {
      final rows = await database.getAll('SELECT 1 FROM $legacyPrefix$table LIMIT 1');
      if (rows.isNotEmpty) return true;
    }
    return false;
  }

  Future<void> _createSchema(sqlite.SqliteWriteContext database) async {
    await database.execute('''
      CREATE TABLE bank_commit (
        uid TEXT PRIMARY KEY NOT NULL,
        parent_uid TEXT,
        is_frozen INTEGER NOT NULL DEFAULT 0,
        format_version INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY (parent_uid) REFERENCES bank_commit(uid)
      )
      ''');
    await database.execute('''
      CREATE TABLE bank_change (
        commit_uid TEXT NOT NULL,
        change_id INTEGER NOT NULL,
        previous_commit_uid TEXT,
        previous_change_id INTEGER,
        change_type TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        PRIMARY KEY (commit_uid, change_id),
        FOREIGN KEY (commit_uid) REFERENCES bank_commit(uid) ON DELETE CASCADE,
        FOREIGN KEY (previous_commit_uid, previous_change_id)
          REFERENCES bank_change(commit_uid, change_id)
      )
      ''');
    await database.execute('''
      CREATE INDEX bank_change_previous_ref_idx
        ON bank_change(previous_commit_uid, previous_change_id)
      ''');
    await database.execute('''
      CREATE TABLE learning_bank (
        id INTEGER PRIMARY KEY,
        head_commit_uid TEXT NOT NULL,
        FOREIGN KEY (head_commit_uid) REFERENCES bank_commit(uid) ON DELETE RESTRICT
      )
      ''');
    await database.execute('''
      CREATE TABLE media (
        id INTEGER PRIMARY KEY,
        path TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        size INTEGER NOT NULL,
        sha256 TEXT NOT NULL UNIQUE
      )
      ''');
    await database.execute('''
      CREATE TABLE exercise_progress (
        id INTEGER PRIMARY KEY,
        learning_bank_id INTEGER NOT NULL,
        active_commit_uid TEXT NOT NULL,
        active_change_id INTEGER NOT NULL,
        UNIQUE (learning_bank_id, active_commit_uid, active_change_id),
        FOREIGN KEY (learning_bank_id) REFERENCES learning_bank(id) ON DELETE CASCADE,
        FOREIGN KEY (active_commit_uid, active_change_id)
          REFERENCES bank_change(commit_uid, change_id) ON DELETE RESTRICT
      )
      ''');
    await database.execute('''
      CREATE TABLE srs_state (
        exercise_progress_id INTEGER PRIMARY KEY,
        state INTEGER NOT NULL,
        step INTEGER,
        stability REAL,
        difficulty REAL,
        due INTEGER NOT NULL,
        last_review INTEGER,
        FOREIGN KEY (exercise_progress_id)
          REFERENCES exercise_progress(id) ON DELETE CASCADE
      )
      ''');
    await database.execute('''
      CREATE TABLE exercise_history (
        id INTEGER PRIMARY KEY,
        exercise_progress_id INTEGER NOT NULL,
        sentence_commit_uid TEXT,
        sentence_change_id INTEGER,
        grade INTEGER NOT NULL,
        answered_at TEXT NOT NULL,
        status INTEGER NOT NULL,
        FOREIGN KEY (sentence_commit_uid, sentence_change_id)
          REFERENCES bank_change(commit_uid, change_id) ON DELETE RESTRICT,
        FOREIGN KEY (exercise_progress_id)
          REFERENCES exercise_progress(id) ON DELETE CASCADE
      )
      ''');
    await database.execute('''
      CREATE TABLE sentence_instance_progress (
        exercise_progress_id INTEGER NOT NULL,
        sentence_id INTEGER NOT NULL,
        shown_count INTEGER NOT NULL,
        accumulated_score REAL NOT NULL,
        is_in_learning INTEGER NOT NULL,
        PRIMARY KEY (exercise_progress_id, sentence_id),
        FOREIGN KEY (exercise_progress_id)
          REFERENCES exercise_progress(id) ON DELETE CASCADE
      )
      ''');
    await database.execute('''
      CREATE TABLE session_result (
        id INTEGER PRIMARY KEY,
        session_type_index INTEGER NOT NULL,
        number_unique_exercises_completed INTEGER NOT NULL,
        total_time_spent_microseconds INTEGER NOT NULL DEFAULT 0
          CHECK (total_time_spent_microseconds >= 0),
        started_at TEXT,
        end_at TEXT,
        learning_bank_id INTEGER NOT NULL,
        bank_commit_uid TEXT NOT NULL,
        FOREIGN KEY (learning_bank_id) REFERENCES learning_bank(id) ON DELETE CASCADE,
        FOREIGN KEY (bank_commit_uid) REFERENCES bank_commit(uid) ON DELETE RESTRICT
      )
      ''');
    await database.execute('''
      CREATE TABLE session_result_status_count (
        id_session_result INTEGER NOT NULL,
        status_index INTEGER NOT NULL,
        number_exercise_completed INTEGER NOT NULL,
        PRIMARY KEY (id_session_result, status_index),
        FOREIGN KEY (id_session_result)
          REFERENCES session_result(id) ON DELETE CASCADE
      )
      ''');
    await database.execute('''
      CREATE TABLE active_session_exercise (
        session_result_id INTEGER NOT NULL,
        exercise_progress_id INTEGER NOT NULL,
        status_index INTEGER NOT NULL,
        training_count INTEGER,
        PRIMARY KEY (session_result_id, exercise_progress_id),
        FOREIGN KEY (session_result_id) REFERENCES session_result(id) ON DELETE CASCADE,
        FOREIGN KEY (exercise_progress_id)
          REFERENCES exercise_progress(id) ON DELETE CASCADE
      )
      ''');
  }
}
