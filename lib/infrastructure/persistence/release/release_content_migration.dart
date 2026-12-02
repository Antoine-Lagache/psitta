import 'dart:convert';

import 'package:psitta/infrastructure/persistence/release/bundled_bank_builder.dart';
import 'package:psitta/infrastructure/persistence/release/release_content_importer.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Replaces the legacy corpus with v0.3 while retaining learner-owned state.
///
/// The operation is restartable: a durable snapshot is committed before any
/// legacy rows are removed. If import or bank construction is interrupted,
/// the next launch clears the partial corpus and resumes from that snapshot.
final class ReleaseContentMigration {
  static const _markerKey = 'release.content_version';
  static const _pending = 'migration_v0_3_pending';
  static const _complete = 'v0_3';

  static const _backupTables = [
    'migration_v03_exercise',
    'migration_v03_srs_state',
    'migration_v03_exercise_history',
    'migration_v03_active_session_exercise',
    'migration_v03_sentence_state',
    'migration_v03_sentence_groups',
    'migration_v03_sentence_instances',
    'migration_v03_progress_exercise',
    'migration_v03_sentence_progress',
  ];

  final sqlite.SqliteDatabase database;
  final ReleaseContentImporter _importer;
  final BundledBankBuilder _bankBuilder;

  ReleaseContentMigration(
    this.database, {
    ReleaseContentImporter? importer,
    BundledBankBuilder? bankBuilder,
  }) : _importer = importer ?? ReleaseContentImporter(database),
       _bankBuilder = bankBuilder ?? BundledBankBuilder();

  Future<void> migrateIfNeeded() async {
    final marker = await database.readTransaction((tx) async {
      final rows = await tx.getAll(
        'SELECT value FROM app_setting WHERE key = ?',
        [_markerKey],
      );
      return rows.isEmpty ? null : rows.single['value'] as String;
    });
    if (marker == _complete) return;

    // Reject a corrupt or incomplete package before touching learner data.
    await _importer.validateRelease();
    await _snapshotUserData();
    await _clearOldCorpus();
    await _importer.importIfEmpty();
    await _bankBuilder.build(database);
    await _restoreUserData();
  }

  Future<void> _snapshotUserData() async {
    await database.writeTransaction((tx) async {
      final markerRows = await tx.getAll(
        'SELECT value FROM app_setting WHERE key = ?',
        [_markerKey],
      );
      if (markerRows.isNotEmpty && markerRows.single['value'] == _complete) return;

      final exerciseBackupExists = await tx.getAll(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'migration_v03_exercise'",
      );
      if (exerciseBackupExists.isNotEmpty) return;

      await tx.execute('''
        CREATE TABLE migration_v03_exercise AS
        SELECT id, type FROM exercise
      ''');
      await tx.execute('''
        CREATE TABLE migration_v03_srs_state AS
        SELECT exercise_id, state, step, stability, difficulty, due, last_review
        FROM srs_state
      ''');
      await tx.execute('''
        CREATE TABLE migration_v03_exercise_history AS
        SELECT id, exercise_id, sentence_instance_id, grade, answered_at, status
        FROM exercise_history
      ''');
      await tx.execute('''
        CREATE TABLE migration_v03_active_session_exercise AS
        SELECT session_result_id, exercise_id, status_index, training_count
        FROM active_session_exercise
      ''');
      await tx.execute('''
        CREATE TABLE migration_v03_sentence_state AS
        SELECT si.id AS sentence_instance_id, si.sentence_group_id,
          ss.shown_count, ss.accumulated_score, ss.is_in_learning
        FROM sentence_instance si
        JOIN sentence_state ss ON ss.sentence_instance_id = si.id
      ''');
      await tx.execute('''
        CREATE TABLE migration_v03_sentence_groups AS
        SELECT id FROM sentence_group
      ''');
      await tx.execute('''
        CREATE TABLE migration_v03_sentence_instances AS
        SELECT id, sentence_group_id FROM sentence_instance
      ''');
      await tx.execute('''
        CREATE TABLE migration_v03_sentence_progress AS
        SELECT exercise_progress_id, sentence_id, shown_count,
          accumulated_score, is_in_learning
        FROM sentence_instance_progress
      ''');

      // v3 may already have bank progress. Resolve its portable exercise ID
      // now, before its commits and changes are discarded.
      await tx.execute('''
        CREATE TABLE migration_v03_progress_exercise (
          exercise_progress_id INTEGER PRIMARY KEY,
          exercise_id INTEGER NOT NULL
        )
      ''');
      final progressRows = await tx.getAll('''
        SELECT p.id AS exercise_progress_id, c.payload_json
        FROM exercise_progress p
        JOIN bank_change c ON c.commit_uid = p.active_commit_uid
          AND c.change_id = p.active_change_id
        WHERE c.change_type = 'add exercise'
      ''');
      for (final row in progressRows) {
        final payload = jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
        final exerciseId = payload['exercise_id'];
        if (exerciseId is! int) {
          throw const FormatException('Existing bank exercise has no numeric exercise_id');
        }
        await tx.execute(
          '''
          INSERT INTO migration_v03_progress_exercise
            (exercise_progress_id, exercise_id) VALUES (?, ?)
          ''',
          [row['exercise_progress_id'], exerciseId],
        );
      }
      await tx.execute(
        '''
        INSERT INTO app_setting (key, value) VALUES (?, ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value
        ''',
        [_markerKey, _pending],
      );
    });
  }

  Future<void> _clearOldCorpus() async {
    await database.writeTransaction((tx) async {
      final markerRows = await tx.getAll(
        'SELECT value FROM app_setting WHERE key = ?',
        [_markerKey],
      );
      if (markerRows.isEmpty || markerRows.single['value'] != _pending) {
        throw StateError('v0.3 migration snapshot is missing');
      }

      // Session totals are learner data; detach them before deleting old banks.
      await tx.execute(
        'UPDATE session_result SET learning_bank_id = NULL, bank_commit_uid = NULL',
      );
      await tx.execute('DELETE FROM active_session_exercise');
      await tx.execute('DELETE FROM exercise_history');
      await tx.execute('DELETE FROM srs_state');
      await tx.execute('DELETE FROM sentence_state');

      await tx.execute('DELETE FROM learning_bank');
      await tx.execute('DELETE FROM exercise_progress');
      await _deleteCommitLeaves(tx);

      await tx.execute('DELETE FROM character_exercise');
      await tx.execute('DELETE FROM word_exercise');
      await tx.execute('DELETE FROM sentence_exercise');
      await tx.execute('DELETE FROM sentence_instance');
      await tx.execute('DELETE FROM sentence_group');
      await tx.execute('DELETE FROM field_value');
      await tx.execute('DELETE FROM content');
      await tx.execute('DELETE FROM field_definition');
      await tx.execute('DELETE FROM media');
      await tx.execute('DELETE FROM exercise');
    });
  }

  Future<void> _deleteCommitLeaves(sqlite.SqliteWriteContext tx) async {
    while (true) {
      final leaves = await tx.getAll('''
        SELECT uid FROM bank_commit
        WHERE uid NOT IN (
          SELECT parent_uid FROM bank_commit WHERE parent_uid IS NOT NULL
        )
      ''');
      if (leaves.isEmpty) {
        final remaining = await tx.getAll('SELECT 1 FROM bank_commit LIMIT 1');
        if (remaining.isNotEmpty) {
          throw StateError('Cannot remove cyclic bank commit ancestry');
        }
        return;
      }
      for (final row in leaves) {
        await tx.execute('DELETE FROM bank_commit WHERE uid = ?', [row['uid']]);
      }
    }
  }

  Future<void> _restoreUserData() async {
    await database.writeTransaction((tx) async {
      final markerRows = await tx.getAll(
        'SELECT value FROM app_setting WHERE key = ?',
        [_markerKey],
      );
      if (markerRows.isNotEmpty && markerRows.single['value'] == _complete) return;
      if (markerRows.isEmpty || markerRows.single['value'] != _pending) {
        throw StateError('v0.3 migration snapshot is missing');
      }

      final oldByType = await _exercisesByType(tx, 'migration_v03_exercise');
      final newByType = await _exercisesByType(tx, 'exercise');
      final oldToNewExercise = _mapExerciseRanks(oldByType, newByType);
      final progressByExercise = await _progressIdsByExercise(tx);
      final oldProgressRows = await tx.getAll(
        'SELECT exercise_progress_id, exercise_id FROM migration_v03_progress_exercise',
      );
      for (final row in oldProgressRows) {
        final oldId = row['exercise_id'] as int;
        final newId = oldToNewExercise[oldId];
        final progressId = newId == null ? null : progressByExercise[newId];
        if (progressId == null) {
          throw StateError('Cannot map prior progress for exercise $oldId');
        }
      }

      final sentenceIds = await _mapSentenceInstanceIds(tx);
      final oldGroupRows = await tx.getAll(
        'SELECT id FROM migration_v03_sentence_groups ORDER BY id',
      );
      final newGroupRows = await tx.getAll('SELECT id FROM sentence_group ORDER BY id');
      final oldGroupRankById = {
        for (var index = 0; index < oldGroupRows.length; index++)
          oldGroupRows[index]['id'] as int: index,
      };
      final newSentenceExercises = await tx.getAll(
        'SELECT sentence_group_id, exercise_id FROM sentence_exercise',
      );
      final progressByGroup = <int, int>{};
      for (final row in newSentenceExercises) {
        final exerciseId = row['exercise_id'] as int;
        final progressId = progressByExercise[exerciseId];
        if (progressId != null) {
          progressByGroup[row['sentence_group_id'] as int] = progressId;
        }
      }
      final newProgressByOldGroup = <int, int>{};
      for (var index = 0; index < oldGroupRows.length; index++) {
        if (index >= newGroupRows.length) break;
        final oldGroupId = oldGroupRows[index]['id'] as int;
        final newGroupId = newGroupRows[index]['id'] as int;
        final progressId = progressByGroup[newGroupId];
        if (progressId != null) newProgressByOldGroup[oldGroupId] = progressId;
      }
      final sentenceChangeIds = await _sentenceChangeIds(tx);
      final bankRows = await tx.getAll('SELECT id, head_commit_uid FROM learning_bank');
      if (bankRows.length != 1) {
        throw StateError('Expected exactly one installed v0.3 learning bank');
      }
      final bankId = bankRows.single['id'] as int;
      final commitUid = bankRows.single['head_commit_uid'] as String;

      final oldSrs = await tx.getAll('SELECT * FROM migration_v03_srs_state');
      for (final row in oldSrs) {
        final oldId = row['exercise_id'] as int;
        final newId = oldToNewExercise[oldId];
        final progressId = newId == null ? null : progressByExercise[newId];
        if (newId == null || progressId == null) {
          throw StateError('Cannot restore FSRS state for old exercise $oldId');
        }
        await tx.execute(
          '''
          UPDATE srs_state SET state = ?, step = ?, stability = ?, difficulty = ?,
            due = ?, last_review = ?, exercise_progress_id = ?
          WHERE exercise_id = ?
          ''',
          [
            row['state'],
            row['step'],
            row['stability'],
            row['difficulty'],
            row['due'],
            row['last_review'],
            progressId,
            newId,
          ],
        );
      }

      final oldSentenceStates = await tx.getAll(
        'SELECT * FROM migration_v03_sentence_state',
      );
      for (final row in oldSentenceStates) {
        final oldSentenceId = row['sentence_instance_id'] as int;
        final newSentenceId = sentenceIds[oldSentenceId];
        if (newSentenceId == null) {
          throw StateError('Cannot restore sentence progress for $oldSentenceId');
        }
        await tx.execute(
          '''
          UPDATE sentence_state SET shown_count = ?, accumulated_score = ?,
            is_in_learning = ? WHERE sentence_instance_id = ?
          ''',
          [
            row['shown_count'],
            row['accumulated_score'],
            row['is_in_learning'],
            newSentenceId,
          ],
        );
      }

      final oldSentenceProgress = await tx.getAll(
        'SELECT * FROM migration_v03_sentence_progress',
      );
      final oldProgressToExercise = {
        for (final row in oldProgressRows)
          row['exercise_progress_id'] as int: row['exercise_id'] as int,
      };
      final restoredSentenceProgress = <(int, int)>{};
      for (final row in oldSentenceProgress) {
        final oldProgressId = row['exercise_progress_id'] as int;
        final oldExerciseId = oldProgressToExercise[oldProgressId];
        final newExerciseId = oldExerciseId == null ? null : oldToNewExercise[oldExerciseId];
        final newProgressId = newExerciseId == null ? null : progressByExercise[newExerciseId];
        final newSentenceId = sentenceIds[row['sentence_id'] as int];
        if (newProgressId == null || newSentenceId == null) {
          throw StateError('Cannot restore sentence-instance progression');
        }
        await tx.execute(
          '''
          INSERT INTO sentence_instance_progress (
            exercise_progress_id, sentence_id, shown_count,
            accumulated_score, is_in_learning
          ) VALUES (?, ?, ?, ?, ?)
          ON CONFLICT (exercise_progress_id, sentence_id) DO UPDATE SET
            shown_count = excluded.shown_count,
            accumulated_score = excluded.accumulated_score,
            is_in_learning = excluded.is_in_learning
          ''',
          [
            newProgressId,
            newSentenceId,
            row['shown_count'],
            row['accumulated_score'],
            row['is_in_learning'],
          ],
        );
        restoredSentenceProgress.add((newProgressId, newSentenceId));
      }
      for (final row in oldSentenceStates) {
        final newSentenceId = sentenceIds[row['sentence_instance_id'] as int]!;
        final oldGroupId = row['sentence_group_id'] as int;
        if (!oldGroupRankById.containsKey(oldGroupId)) {
          throw StateError('Cannot map old sentence group $oldGroupId');
        }
        final progressId = newProgressByOldGroup[oldGroupId];
        if (progressId == null || restoredSentenceProgress.contains((progressId, newSentenceId))) {
          continue;
        }
        await tx.execute(
          '''
          INSERT INTO sentence_instance_progress (
            exercise_progress_id, sentence_id, shown_count,
            accumulated_score, is_in_learning
          ) VALUES (?, ?, ?, ?, ?)
          ON CONFLICT (exercise_progress_id, sentence_id) DO UPDATE SET
            shown_count = excluded.shown_count,
            accumulated_score = excluded.accumulated_score,
            is_in_learning = excluded.is_in_learning
          ''',
          [
            progressId,
            newSentenceId,
            row['shown_count'],
            row['accumulated_score'],
            row['is_in_learning'],
          ],
        );
      }

      final oldHistory = await tx.getAll(
        'SELECT * FROM migration_v03_exercise_history ORDER BY id',
      );
      for (final row in oldHistory) {
        final oldExerciseId = row['exercise_id'] as int;
        final newExerciseId = oldToNewExercise[oldExerciseId];
        final progressId = newExerciseId == null ? null : progressByExercise[newExerciseId];
        if (newExerciseId == null || progressId == null) {
          throw StateError('Cannot restore answer history for exercise $oldExerciseId');
        }
        final oldSentenceId = row['sentence_instance_id'] as int?;
        final newSentenceId = oldSentenceId == null ? null : sentenceIds[oldSentenceId];
        if (oldSentenceId != null && newSentenceId == null) {
          throw StateError('Cannot restore sentence answer reference $oldSentenceId');
        }
        final sentenceChangeId = newSentenceId == null
            ? null
            : sentenceChangeIds[newSentenceId];
        if (newSentenceId != null && sentenceChangeId == null) {
          throw StateError('New sentence $newSentenceId has no bank change');
        }
        await tx.execute(
          '''
          INSERT INTO exercise_history (
            id, exercise_id, sentence_instance_id, grade, answered_at, status,
            exercise_progress_id, sentence_commit_uid, sentence_change_id
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
          [
            row['id'],
            newExerciseId,
            newSentenceId,
            row['grade'],
            row['answered_at'],
            row['status'],
            progressId,
            newSentenceId == null ? null : commitUid,
            sentenceChangeId,
          ],
        );
      }

      final oldActive = await tx.getAll(
        'SELECT * FROM migration_v03_active_session_exercise',
      );
      for (final row in oldActive) {
        final oldExerciseId = row['exercise_id'] as int;
        final newExerciseId = oldToNewExercise[oldExerciseId];
        final progressId = newExerciseId == null ? null : progressByExercise[newExerciseId];
        if (newExerciseId == null || progressId == null) {
          throw StateError('Cannot restore active session exercise $oldExerciseId');
        }
        await tx.execute(
          '''
          INSERT INTO active_session_exercise (
            session_result_id, exercise_id, status_index, training_count,
            exercise_progress_id
          ) VALUES (?, ?, ?, ?, ?)
          ''',
          [
            row['session_result_id'],
            newExerciseId,
            row['status_index'],
            row['training_count'],
            progressId,
          ],
        );
      }

      await tx.execute(
        'UPDATE session_result SET learning_bank_id = ?, bank_commit_uid = ?',
        [bankId, commitUid],
      );
      for (final table in _backupTables) {
        await tx.execute('DROP TABLE $table');
      }
      await tx.execute(
        '''
        UPDATE app_setting SET value = ? WHERE key = ?
        ''',
        [_complete, _markerKey],
      );
    });
  }

  Future<Map<String, List<int>>> _exercisesByType(
    sqlite.SqliteReadContext tx,
    String table,
  ) async {
    final rows = await tx.getAll('SELECT id, type FROM $table ORDER BY id');
    final result = <String, List<int>>{};
    for (final row in rows) {
      final type = row['type'] as String;
      if (!const {'word', 'sentence', 'character'}.contains(type)) {
        throw StateError('Unsupported legacy exercise type "$type"');
      }
      result.putIfAbsent(type, () => []).add(row['id'] as int);
    }
    return result;
  }

  Map<int, int> _mapExerciseRanks(
    Map<String, List<int>> oldByType,
    Map<String, List<int>> newByType,
  ) {
    final result = <int, int>{};
    if (oldByType.values.every((ids) => ids.isEmpty)) return result;
    for (final type in const ['word', 'sentence', 'character']) {
      final oldIds = oldByType[type] ?? const <int>[];
      final newIds = newByType[type] ?? const <int>[];
      if (oldIds.length != newIds.length) {
        throw StateError(
          'Cannot safely migrate $type progress: ${oldIds.length} old exercises, '
          '${newIds.length} in v0.3',
        );
      }
      for (var index = 0; index < oldIds.length; index++) {
        result[oldIds[index]] = newIds[index];
      }
    }
    return result;
  }

  Future<Map<int, int>> _progressIdsByExercise(sqlite.SqliteReadContext tx) async {
    final rows = await tx.getAll('''
      SELECT p.id AS progress_id, c.payload_json
      FROM exercise_progress p
      JOIN bank_change c ON c.commit_uid = p.active_commit_uid
        AND c.change_id = p.active_change_id
      WHERE c.change_type = 'add exercise'
    ''');
    final result = <int, int>{};
    for (final row in rows) {
      final payload = jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
      final exerciseId = payload['exercise_id'];
      if (exerciseId is! int) throw const FormatException('Invalid v0.3 exercise payload');
      result[exerciseId] = row['progress_id'] as int;
    }
    return result;
  }

  Future<Map<int, int>> _mapSentenceInstanceIds(sqlite.SqliteReadContext tx) async {
    final oldGroups = await tx.getAll(
      'SELECT id FROM migration_v03_sentence_groups ORDER BY id',
    );
    final newGroups = await tx.getAll('SELECT id FROM sentence_group ORDER BY id');
    if (oldGroups.isEmpty) return const {};
    if (oldGroups.length != newGroups.length) {
      throw StateError(
        'Cannot safely migrate sentence progress: sentence group count changed',
      );
    }
    final oldInstances = await tx.getAll('''
      SELECT id, sentence_group_id FROM migration_v03_sentence_instances
      ORDER BY sentence_group_id, id
    ''');
    final newInstances = await tx.getAll('''
      SELECT id, sentence_group_id FROM sentence_instance
      ORDER BY sentence_group_id, id
    ''');
    final oldByGroup = <int, List<int>>{};
    final newByGroup = <int, List<int>>{};
    for (final row in oldInstances) {
      oldByGroup.putIfAbsent(row['sentence_group_id'] as int, () => []).add(row['id'] as int);
    }
    for (final row in newInstances) {
      newByGroup.putIfAbsent(row['sentence_group_id'] as int, () => []).add(row['id'] as int);
    }
    final result = <int, int>{};
    for (var groupIndex = 0; groupIndex < oldGroups.length; groupIndex++) {
      final oldGroup = oldGroups[groupIndex]['id'] as int;
      final newGroup = newGroups[groupIndex]['id'] as int;
      final oldIds = oldByGroup[oldGroup] ?? const <int>[];
      final newIds = newByGroup[newGroup] ?? const <int>[];
      if (oldIds.length != newIds.length) {
        throw StateError('Cannot safely migrate sentence group rank ${groupIndex + 1}');
      }
      for (var instanceIndex = 0; instanceIndex < oldIds.length; instanceIndex++) {
        result[oldIds[instanceIndex]] = newIds[instanceIndex];
      }
    }
    return result;
  }

  Future<Map<int, int>> _sentenceChangeIds(sqlite.SqliteReadContext tx) async {
    final rows = await tx.getAll(
      "SELECT change_id, payload_json FROM bank_change WHERE change_type = 'add sentence'",
    );
    final result = <int, int>{};
    for (final row in rows) {
      final payload = jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
      final sentenceId = payload['sentence_id'];
      if (sentenceId is! int) throw const FormatException('Invalid sentence payload');
      result[sentenceId] = row['change_id'] as int;
    }
    return result;
  }
}
