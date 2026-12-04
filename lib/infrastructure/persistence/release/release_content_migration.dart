import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/infrastructure/persistence/database/migrations/v3_learning_banks_schema.dart';
import 'package:psitta/infrastructure/persistence/release/release_bank_root.dart';
import 'package:psitta/infrastructure/persistence/release/release_content_importer.dart';
import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_profile_repository.dart';
import 'package:psitta/domain/learning_bank/session_profile.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Installs the v0.3 bank and carries 0.1/0.2 learner data over to it.
///
/// Schema migration V3 leaves the 0.2 tables under the `legacy_` prefix when
/// they hold learner data. In one transaction, this migration:
/// 1. reads the legacy learner data and matches every legacy exercise to its
///    v0.3 exercise;
/// 2. drops the legacy tables, including the old corpus;
/// 3. installs the v0.3 corpus as the frozen root of the bank;
/// 4. attaches FSRS state, sentence progress, answer history and sessions to
///    the new exercises;
/// 5. moves the session settings into the custom profile, in a local draft.
///
/// Exercises are matched per type in legacy ID order, which is the source
/// order used by every earlier importer. Each match is confirmed by comparing
/// the front HTML, which v0.3 left unchanged (audio is only on the back). A
/// type absent from the legacy database, such as kana for a 0.1 learner,
/// starts with fresh progress. Any other mismatch aborts the transaction and
/// leaves the database untouched, so the migration is retried at next launch.
final class ReleaseContentMigration {
  final sqlite.SqliteDatabase database;
  final ReleaseContentImporter _importer;

  ReleaseContentMigration(this.database, {ReleaseContentImporter? importer})
    : _importer = importer ?? ReleaseContentImporter();

  /// Whether the bank is missing or legacy learner data awaits migration.
  Future<bool> isNeeded() => database.readTransaction(
    (tx) async => !await _hasBank(tx) || await _hasLegacyTables(tx),
  );

  /// Returns whether the database was changed.
  Future<bool> migrateIfNeeded() async {
    if (!await isNeeded()) return false;

    // Validate the packaged corpus before any write.
    final corpus = await _importer.load();
    final root = ReleaseBankRoot.fromCorpus(corpus);
    final target = _TargetCorpus(root);

    await database.writeTransaction((tx) async {
      final hasLegacy = await _hasLegacyTables(tx);
      if (await _hasBank(tx)) {
        if (!hasLegacy) return;
        throw StateError('Legacy tables remain next to an installed learning bank');
      }
      final legacy = hasLegacy ? await _LegacyData.read(tx) : null;
      final mapping = legacy == null ? null : _ExerciseMapping.match(legacy, target);
      if (hasLegacy) await _dropLegacyTables(tx);

      await _importer.insertMediaCatalog(tx, corpus);
      final bankId = await LearningBankRepository(
        database,
      ).installRootInTransaction(tx, commit: root.commit, changes: root.changes);

      if (legacy != null && mapping != null) {
        await _attach(tx, legacy, mapping, target, bankId.value);
        await _migrateLegacySettings(tx);
      }
    });
    return true;
  }

  /// Moves the 0.1/0.2 session settings into the custom profile and activates
  /// it, so sessions stay the same after the update. Settings never saved
  /// take the 0.2 defaults; an unreadable value falls back to its default.
  Future<void> _migrateLegacySettings(sqlite.SqliteWriteContext tx) async {
    final stored = {
      for (final row in await tx.getAll(
        "SELECT key, value FROM app_setting WHERE key LIKE 'sessions.%'",
      ))
        row['key'] as String: row['value'] as String,
    };
    int count(String key, int fallback, {int minimum = 0}) {
      final value = int.tryParse(stored[key] ?? '');
      return value == null || value < minimum || value > SessionProfileValues.maxCount
          ? fallback
          : value;
    }

    var reviews = count(
      'sessions.reviews.max_count.v2',
      count('sessions.reviews.max_count', -1, minimum: -1),
      minimum: -1,
    );
    if (!stored.containsKey('sessions.reviews.max_count.v2') && reviews == 9999) {
      reviews = SessionProfileValues.unlimitedReviews;
    }
    final profiles = SessionProfileRepository(database);
    await profiles.updateCustomInTransaction(
      tx,
      SessionProfileValues(
        newCounts: {
          'character': count('sessions.characters.new_count', 5),
          'word': count('sessions.words.new_count', 4),
          'sentence': count('sessions.sentences.new_count', 3),
        },
        maxReviewCount: reviews,
        hiddenExerciseTypes: {
          if (stored['sessions.characters.enabled'] == 'false') 'character',
        },
      ),
    );
    await profiles.selectProfileInTransaction(tx, SessionProfile.customId);
    await tx.execute("DELETE FROM app_setting WHERE key LIKE 'sessions.%'");
  }

  Future<bool> _hasBank(sqlite.SqliteReadContext tx) async =>
      (await tx.getAll('SELECT 1 FROM learning_bank LIMIT 1')).isNotEmpty;

  Future<bool> _hasLegacyTables(sqlite.SqliteReadContext tx) async {
    final rows = await tx.getAll(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      ['${V3LearningBanksSchema.legacyPrefix}exercise'],
    );
    return rows.isNotEmpty;
  }

  Future<void> _dropLegacyTables(sqlite.SqliteWriteContext tx) async {
    for (final table in V3LearningBanksSchema.legacyTables) {
      await tx.execute('DROP TABLE ${V3LearningBanksSchema.legacyPrefix}$table');
    }
  }

  Future<void> _attach(
    sqlite.SqliteWriteContext tx,
    _LegacyData legacy,
    _ExerciseMapping mapping,
    _TargetCorpus target,
    int bankId,
  ) async {
    final progressByChange = {
      for (final row in await tx.getAll(
        'SELECT id, active_change_id FROM exercise_progress WHERE learning_bank_id = ?',
        [bankId],
      ))
        row['active_change_id'] as int: row['id'] as int,
    };
    int progressFor(int legacyExerciseId) {
      final exerciseId = mapping.exercises[legacyExerciseId];
      final changeId = exerciseId == null ? null : target.exerciseChanges[exerciseId];
      final progressId = changeId == null ? null : progressByChange[changeId];
      if (progressId == null) {
        throw StateError('No v0.3 progress for legacy exercise $legacyExerciseId');
      }
      return progressId;
    }

    await tx.executeBatch(
      '''
      UPDATE srs_state SET state = ?, step = ?, stability = ?, difficulty = ?,
        due = ?, last_review = ?
      WHERE exercise_progress_id = ?
      ''',
      [
        for (final row in legacy.srs)
          [
            row['state'],
            row['step'],
            row['stability'],
            row['difficulty'],
            row['due'],
            row['last_review'],
            progressFor(row['exercise_id'] as int),
          ],
      ],
    );

    await tx.executeBatch(
      '''
      INSERT INTO sentence_instance_progress (
        exercise_progress_id, sentence_id, shown_count, accumulated_score,
        is_in_learning
      ) VALUES (?, ?, ?, ?, ?)
      ''',
      [
        for (final row in legacy.sentenceStates)
          [
            progressFor(mapping.sentenceExerciseByInstance(row['sentence_instance_id'])),
            mapping.sentence(row['sentence_instance_id']),
            row['shown_count'],
            row['accumulated_score'],
            row['is_in_learning'],
          ],
      ],
    );

    await tx.executeBatch(
      '''
      INSERT INTO exercise_history (
        id, exercise_progress_id, sentence_commit_uid, sentence_change_id,
        grade, answered_at, status
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        for (final row in legacy.history)
          () {
            final instanceId = row['sentence_instance_id'];
            final sentenceChange = instanceId == null
                ? null
                : target.sentenceChanges[mapping.sentence(instanceId)];
            return [
              row['id'],
              progressFor(row['exercise_id'] as int),
              sentenceChange?.commitUid.value,
              sentenceChange?.changeId,
              row['grade'],
              row['answered_at'],
              row['status'],
            ];
          }(),
      ],
    );

    await tx.executeBatch(
      '''
      INSERT INTO session_result (
        id, session_type_index, number_unique_exercises_completed,
        total_time_spent_microseconds, started_at, end_at, learning_bank_id,
        bank_commit_uid
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        for (final row in legacy.sessions)
          [
            row['id'],
            row['session_type_index'],
            row['number_unique_exercises_completed'],
            row['total_time_spent_microseconds'],
            row['started_at'],
            row['end_at'],
            bankId,
            target.root.commit.uid.value,
          ],
      ],
    );
    await tx.executeBatch(
      '''
      INSERT INTO session_result_status_count (
        id_session_result, status_index, number_exercise_completed
      ) VALUES (?, ?, ?)
      ''',
      [
        for (final row in legacy.sessionStatusCounts)
          [
            row['id_session_result'],
            row['status_index'],
            row['number_exercise_completed'],
          ],
      ],
    );
    await tx.executeBatch(
      '''
      INSERT INTO active_session_exercise (
        session_result_id, exercise_progress_id, status_index, training_count
      ) VALUES (?, ?, ?, ?)
      ''',
      [
        for (final row in legacy.activeSessionExercises)
          [
            row['session_result_id'],
            progressFor(row['exercise_id'] as int),
            row['status_index'],
            row['training_count'],
          ],
      ],
    );
  }
}

/// The v0.3 entities needed for matching, read from the root changes.
final class _TargetCorpus {
  final ReleaseBankRoot root;

  /// Exercise IDs per type, in pedagogical order.
  final exercisesByType = <String, List<int>>{};

  /// Front HTML of word and character exercises, by exercise ID.
  final fronts = <int, String>{};

  /// Sentence IDs of each sentence exercise, in group order.
  final sentencesByExercise = <int, List<int>>{};

  /// Front HTML of each sentence, by sentence ID.
  final sentenceFronts = <int, String>{};

  /// Change ID of each `add exercise` change, by exercise ID.
  final exerciseChanges = <int, int>{};

  /// Change of each `add sentence` change, by sentence ID.
  final sentenceChanges = <int, BankChangeRef>{};

  _TargetCorpus(this.root) {
    final contentFronts = <int, String>{};
    final sentenceContents = <int, int>{};
    final groupSentences = <int, List<int>>{};
    for (final change in root.changes) {
      final payload = change.payload;
      switch (change.changeType) {
        case 'add content':
          final fields = payload['fields'] as List;
          final front = fields.cast<Map>().firstWhere(
            (field) => field['side'] == 'front',
          );
          contentFronts[payload['content_id'] as int] = front['text_value'] as String;
        case 'add sentence':
          final id = payload['sentence_id'] as int;
          sentenceContents[id] = payload['content_id'] as int;
          sentenceChanges[id] = change.ref;
        case 'add sentence group':
          groupSentences[payload['sentence_group_id'] as int] =
              (payload['sentence_ids'] as List).cast<int>();
      }
    }
    for (final MapEntry(key: id, value: contentId) in sentenceContents.entries) {
      sentenceFronts[id] = contentFronts[contentId]!;
    }
    for (final change in root.changes.where((c) => c.changeType == 'add exercise')) {
      final payload = change.payload;
      final id = payload['exercise_id'] as int;
      final type = payload['exercise_type'] as String;
      exerciseChanges[id] = change.ref.changeId;
      exercisesByType.putIfAbsent(type, () => []).add(id);
      if (type == 'sentence') {
        sentencesByExercise[id] = groupSentences[payload['sentence_group_id'] as int]!;
      } else {
        fronts[id] = contentFronts[payload['content_id'] as int]!;
      }
    }
  }
}

/// Learner data and the content needed to identify legacy exercises.
final class _LegacyData {
  /// Legacy exercise IDs per type, in ID order.
  final Map<String, List<int>> exercisesByType;

  /// Front HTML of legacy word and character exercises, by exercise ID.
  final Map<int, String> fronts;

  /// Legacy sentence instances of each sentence exercise, in ID order.
  final Map<int, List<({int id, String front})>> instancesByExercise;

  final List<Map<String, Object?>> srs;
  final List<Map<String, Object?>> sentenceStates;
  final List<Map<String, Object?>> history;
  final List<Map<String, Object?>> sessions;
  final List<Map<String, Object?>> sessionStatusCounts;
  final List<Map<String, Object?>> activeSessionExercises;

  _LegacyData._({
    required this.exercisesByType,
    required this.fronts,
    required this.instancesByExercise,
    required this.srs,
    required this.sentenceStates,
    required this.history,
    required this.sessions,
    required this.sessionStatusCounts,
    required this.activeSessionExercises,
  });

  static Future<_LegacyData> read(sqlite.SqliteReadContext tx) async {
    const p = V3LearningBanksSchema.legacyPrefix;
    final exercisesByType = <String, List<int>>{};
    for (final row in await tx.getAll('SELECT id, type FROM ${p}exercise ORDER BY id')) {
      exercisesByType.putIfAbsent(row['type'] as String, () => []).add(row['id'] as int);
    }
    String frontQuery(String table) =>
        '''
        SELECT x.exercise_id AS id, fv.text_value AS front
        FROM $p$table x
        JOIN ${p}field_value fv ON fv.content_id = x.content_id
        JOIN ${p}field_definition fd
          ON fd.id = fv.field_definition_id AND fd.side = 'front'
        ''';
    final fronts = <int, String>{};
    for (final table in ['word_exercise', 'character_exercise']) {
      for (final row in await tx.getAll(frontQuery(table))) {
        final id = row['id'] as int;
        if (fronts.containsKey(id)) {
          throw StateError('Legacy exercise $id has several front fields');
        }
        fronts[id] = row['front'] as String? ?? '';
      }
    }
    final instancesByExercise = <int, List<({int id, String front})>>{};
    for (final row in await tx.getAll('''
      SELECT se.exercise_id, si.id, fv.text_value AS front
      FROM ${p}sentence_exercise se
      JOIN ${p}sentence_instance si ON si.sentence_group_id = se.sentence_group_id
      JOIN ${p}field_value fv ON fv.content_id = si.content_id
      JOIN ${p}field_definition fd
        ON fd.id = fv.field_definition_id AND fd.side = 'front'
      ORDER BY se.exercise_id, si.id
      ''')) {
      instancesByExercise.putIfAbsent(row['exercise_id'] as int, () => []).add((
        id: row['id'] as int,
        front: row['front'] as String? ?? '',
      ));
    }
    return _LegacyData._(
      exercisesByType: exercisesByType,
      fronts: fronts,
      instancesByExercise: instancesByExercise,
      srs: await tx.getAll('SELECT * FROM ${p}srs_state'),
      sentenceStates: await tx.getAll(
        'SELECT * FROM ${p}sentence_state ORDER BY sentence_instance_id',
      ),
      history: await tx.getAll('SELECT * FROM ${p}exercise_history ORDER BY id'),
      sessions: await tx.getAll('SELECT * FROM ${p}session_result ORDER BY id'),
      sessionStatusCounts: await tx.getAll(
        'SELECT * FROM ${p}session_result_status_count',
      ),
      activeSessionExercises: await tx.getAll(
        'SELECT * FROM ${p}active_session_exercise',
      ),
    );
  }
}

/// Matches legacy exercises and sentence instances to their v0.3 identities.
final class _ExerciseMapping {
  /// v0.3 exercise ID by legacy exercise ID.
  final exercises = <int, int>{};

  /// v0.3 sentence ID by legacy sentence instance ID.
  final _sentences = <int, int>{};

  /// Legacy sentence exercise ID by legacy sentence instance ID.
  final _sentenceExercises = <int, int>{};

  _ExerciseMapping._();

  static _ExerciseMapping match(_LegacyData legacy, _TargetCorpus target) {
    final mapping = _ExerciseMapping._();
    for (final type in legacy.exercisesByType.keys) {
      if (!const {'word', 'sentence', 'character'}.contains(type)) {
        throw StateError('Unsupported legacy exercise type "$type"');
      }
    }
    for (final MapEntry(key: type, value: oldIds) in legacy.exercisesByType.entries) {
      final newIds = target.exercisesByType[type] ?? const <int>[];
      if (oldIds.length != newIds.length) {
        throw StateError(
          'Cannot migrate $type progress: ${oldIds.length} legacy exercises, '
          '${newIds.length} in v0.3',
        );
      }
      for (var index = 0; index < oldIds.length; index++) {
        final oldId = oldIds[index];
        final newId = newIds[index];
        if (type == 'sentence') {
          mapping._matchSentences(oldId, newId, legacy, target);
        } else if (legacy.fronts[oldId] != target.fronts[newId]) {
          throw StateError(
            'Legacy $type exercise $oldId does not match v0.3 exercise $newId',
          );
        }
        mapping.exercises[oldId] = newId;
      }
    }
    return mapping;
  }

  void _matchSentences(int oldId, int newId, _LegacyData legacy, _TargetCorpus target) {
    final oldInstances = legacy.instancesByExercise[oldId] ?? const [];
    final newSentences = target.sentencesByExercise[newId]!;
    if (oldInstances.length != newSentences.length) {
      throw StateError(
        'Legacy sentence exercise $oldId does not match v0.3 exercise $newId',
      );
    }
    for (var index = 0; index < oldInstances.length; index++) {
      final instance = oldInstances[index];
      if (instance.front != target.sentenceFronts[newSentences[index]]) {
        throw StateError('Legacy sentence ${instance.id} does not match v0.3 sentence');
      }
      _sentences[instance.id] = newSentences[index];
      _sentenceExercises[instance.id] = oldId;
    }
  }

  int sentence(Object? legacyInstanceId) =>
      _sentences[legacyInstanceId] ??
      (throw StateError('Unknown legacy sentence instance $legacyInstanceId'));

  int sentenceExerciseByInstance(Object? legacyInstanceId) =>
      _sentenceExercises[legacyInstanceId] ??
      (throw StateError('Unknown legacy sentence instance $legacyInstanceId'));
}
