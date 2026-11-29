import 'package:psitta/infrastructure/persistence/mappers/exercise/word_exercise_mapper.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/srs/sentence_state.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_change_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_exercise_history_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/exercise_progress_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/learning_bank_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/sentence_instance_progress_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/srs_state_dao.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';
import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

import 'package:psitta/domain/exercise/exercise.dart';

import 'package:psitta/infrastructure/persistence/mappers/exercise_history_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/sentence_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/character_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/sentence_mapper.dart';

/// Reconstructs and persists complete exercise aggregates across their tables.
class ExerciseRepository {
  final sqlite.SqliteDatabase database;

  ExerciseRepository(this.database);

  final _bankChanges = BankChangeDao();
  final _progress = ExerciseProgressDao();
  final _bankHistory = BankExerciseHistoryDao();
  final _srs = SrsStateDao();
  final _sentenceProgress = SentenceInstanceProgressDao();

  Future<BankState> _stateForBank(
    sqlite.SqliteReadContext tx,
    LearningBankId bankId,
  ) async {
    final bank = await LearningBankDao().getById(tx, bankId);
    if (bank == null) throw StateError('Missing learning bank: $bankId');
    return LearningBankRepository(database).getStateAt(tx, bank.headCommitUid);
  }

  Future<BankChange> _requireChange(sqlite.SqliteReadContext tx, ChangeId id) async {
    final change = await _bankChanges.getById(
      tx,
      BankChangeRef(commitUid: id.commitUid, changeId: id.changeId),
    );
    if (change == null) throw StateError('Missing editorial change: $id');
    return change;
  }

  Future<Exercise?> getById(ExerciseProgressId id) {
    return database.readTransaction((tx) async {
      final progress = await _progress.getById(tx, id);
      if (progress == null) return null;
      final state = await _stateForBank(tx, progress.bankId);
      return getByIdInTransaction(tx, id, progress.bankId, state);
    });
  }

  /// Reuses the caller's editorial snapshot, including when resuming a session.
  Future<Exercise> getByIdInTransaction(
    sqlite.SqliteReadContext tx,
    ExerciseProgressId id,
    LearningBankId bankId,
    BankState state, {
    ExerciseResume? resume,
  }) async {
    final progress = await _progress.getById(tx, id);
    if (progress == null || progress.bankId != bankId) {
      throw StateError('Missing progression $id in bank $bankId');
    }
    if (resume != null && resume.exerciseId != id) {
      throw ArgumentError('Resume belongs to a different progression');
    }
    final change = await _requireChange(tx, progress.exerciseId);
    final srs = await _srs.getById(tx, id);
    if (srs == null) throw StateError('Missing SRS state for progression $id');
    final status =
        resume?.status ??
        (srs.lastReview == null ? ExerciseStatus.newExercise : ExerciseStatus.toReview);
    final Exercise exercise;
    switch (change.payload['exercise_type']) {
      case 'word':
        exercise = WordExerciseMapper.fromBankChange(
          change: change,
          state: state,
          progressId: id,
          srsState: srs,
          status: status,
        );
        break;
      case 'character':
        exercise = CharacterExerciseMapper.fromBankChange(
          change: change,
          state: state,
          progressId: id,
          srsState: srs,
          status: status,
        );
        break;
      case 'sentence':
        final group = await _loadSentenceGroup(tx, id, state, change);
        exercise = SentenceExerciseMapper.fromBankChange(
          change: change,
          state: state,
          progressId: id,
          srsState: srs,
          status: status,
          sentences: group,
        );
        break;
      default:
        throw StateError('Unsupported exercise type: ${change.payload['exercise_type']}');
    }
    final training = resume?.trainingCount;
    if (training != null) {
      if (training < 0 || training > exercise.trainingCountMax) {
        throw StateError('Invalid resumed training count');
      }
      exercise.trainingCount = training;
    }
    return exercise;
  }

  Future<SentenceGroup> _loadSentenceGroup(
    sqlite.SqliteReadContext tx,
    ExerciseProgressId id,
    BankState state,
    BankChange change,
  ) async {
    final groupRef = BankReferenceMapper.sentenceGroup(
      state,
      change.payload['sentence_group_id'] as int,
    );
    final groupChange = await _requireChange(tx, groupRef);
    final states = {
      for (final entry in await _sentenceProgress.getByExercise(tx, id))
        entry.id.sentenceId: entry.state,
    };
    final sentences = [
      for (final raw in groupChange.payload['sentence_ids'] as List)
        SentenceMapper.instanceFromBankChange(
          change: await _requireChange(
            tx,
            BankReferenceMapper.sentence(state, raw as int),
          ),
          state: state,
          progress: states[raw] ?? SentenceState(),
        ),
    ];
    return SentenceMapper.groupFromBankChange(
      change: groupChange,
      state: state,
      sentences: sentences,
    );
  }

  Future<List<Exercise>> getDueExercises(
    LearningBankId bankId,
    DateTime now,
    int count,
    String? type,
  ) {
    return database.readTransaction((tx) async {
      final ids = await _srs.getDueExercises(
        tx,
        bankId,
        now.microsecondsSinceEpoch,
        count,
        type,
      );
      final state = await _stateForBank(tx, bankId);
      return [for (final id in ids) await getByIdInTransaction(tx, id, bankId, state)];
    });
  }

  Future<List<Exercise>> getNewExercises(LearningBankId bankId, int count, String? type) {
    return database.readTransaction((tx) async {
      final ids = await _srs.getNewExercises(tx, bankId, count, type);
      final state = await _stateForBank(tx, bankId);
      return [for (final id in ids) await getByIdInTransaction(tx, id, bankId, state)];
    });
  }

  /// Selects both queues against one editorial and SQLite snapshot.
  Future<({CommitUid commitUid, List<Exercise> exercises})> selectForSession(
    LearningBankId bankId,
    DateTime now, {
    required int reviewCount,
    required int newCount,
    required String type,
  }) {
    return database.readTransaction((tx) async {
      final state = await _stateForBank(tx, bankId);
      final ids = [
        ...await _srs.getDueExercises(
          tx,
          bankId,
          now.microsecondsSinceEpoch,
          reviewCount,
          type,
        ),
        ...await _srs.getNewExercises(tx, bankId, newCount, type),
      ];
      return (
        commitUid: state.headCommitUid,
        exercises: [
          for (final id in ids) await getByIdInTransaction(tx, id, bankId, state),
        ],
      );
    });
  }

  Future<int> countDueExercises(LearningBankId bankId, DateTime now, String? type) =>
      database.readTransaction(
        (tx) => _srs.countDueExercises(tx, bankId, now.microsecondsSinceEpoch, type),
      );

  Future<int> countNewExercises(LearningBankId bankId, String? type) =>
      database.readTransaction((tx) => _srs.countNewExercises(tx, bankId, type));

  Future<Map<String, ({int notStarted, int started, int mastered})>> countProgressByType(
    LearningBankId bankId,
  ) => database.readTransaction((tx) => _srs.countProgressByType(tx, bankId));

  Future<void> save(Exercise exercise) async {
    await database.writeTransaction((tx) => saveInTransaction(tx, exercise));
    exercise.newHistoryEntry.clear();
  }

  Future<void> saveInTransaction(sqlite.SqliteWriteContext tx, Exercise exercise) async {
    final progress = await _progress.getById(tx, exercise.id);
    if (progress == null || progress.exerciseId != exercise.exerciseId) {
      throw StateError('Exercise does not match its persisted progression');
    }
    await _srs.update(tx, exercise.id, exercise.srsState);
    if (exercise is SentenceExercise) {
      for (final sentence in exercise.sentences.sentences) {
        await _sentenceProgress.upsert(
          tx,
          SentenceInstanceProgressId((exercise.id, sentence.entityId)),
          sentence.state,
        );
      }
    }
    await _bankHistory.insertAll(
      tx,
      exercise.newHistoryEntry.map(ExerciseHistoryMapper.toBankHistory).toList(),
    );
  }

  Future<void> resetProgress(ExerciseProgressId id) {
    return database.writeTransaction((tx) async {
      if (await _progress.getById(tx, id) == null) {
        throw StateError('Missing progression: $id');
      }
      await _srs.update(tx, id, SRSState(exerciseId: id));
      for (final entry in await _sentenceProgress.getByExercise(tx, id)) {
        await _sentenceProgress.upsert(tx, entry.id, SentenceState());
      }
      await _bankHistory.deleteAll(tx, id);
    });
  }
}
