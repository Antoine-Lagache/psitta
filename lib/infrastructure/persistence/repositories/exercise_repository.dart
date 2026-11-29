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
import 'package:psitta/domain/exercise/character_exercise.dart';

import 'package:psitta/infrastructure/persistence/dao/exercise_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/exercise_history_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/sentence_group_dao.dart';

import 'package:psitta/infrastructure/persistence/mappers/exercise_history_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/sentence_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/character_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/sentence_mapper.dart';

/// Reconstructs and persists complete exercise aggregates across their tables.
class ExerciseRepository {
  final sqlite.SqliteDatabase database;

  final ExerciseDao _exerciseDao;
  final ExerciseHistoryDao _historyDao;
  final SentenceGroupDao _sentencesDao;

  ExerciseRepository(this.database)
    : _exerciseDao = ExerciseDao(database),
      _historyDao = ExerciseHistoryDao(database),
      _sentencesDao = SentenceGroupDao(database);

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

  Future<BankChange> _requireChange(
    sqlite.SqliteReadContext tx,
    ChangeId id,
  ) async {
    final change = await _bankChanges.getById(
      tx,
      BankChangeRef(commitUid: id.commitUid, changeId: id.changeId),
    );
    if (change == null) throw StateError('Missing editorial change: $id');
    return change;
  }

  Future<Exercise?> getByProgressId(ExerciseProgressId id) {
    return database.readTransaction((tx) async {
      final progress = await _progress.getById(tx, id);
      if (progress == null) return null;
      final state = await _stateForBank(tx, progress.bankId);
      return getByProgressIdInTransaction(tx, id, progress.bankId, state);
    });
  }

  /// Reuses the caller's editorial snapshot, including when resuming a session.
  Future<Exercise> getByProgressIdInTransaction(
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
    final status = resume?.status ??
        (await _bankHistory.hasHistory(tx, id)
            ? ExerciseStatus.toReview
            : ExerciseStatus.newExercise);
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
        final group = SentenceMapper.groupFromBankChange(
          change: groupChange,
          state: state,
          sentences: sentences,
        );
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

  Future<List<Exercise>> getBankDueExercises(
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
      return [
        for (final id in ids) await getByProgressIdInTransaction(tx, id, bankId, state),
      ];
    });
  }

  Future<List<Exercise>> getBankNewExercises(
    LearningBankId bankId,
    int count,
    String? type,
  ) {
    return database.readTransaction((tx) async {
      final ids = await _srs.getNewExercises(tx, bankId, count, type);
      final state = await _stateForBank(tx, bankId);
      return [
        for (final id in ids) await getByProgressIdInTransaction(tx, id, bankId, state),
      ];
    });
  }

  Future<int> countBankDueExercises(
    LearningBankId bankId,
    DateTime now,
    String? type,
  ) => database.readTransaction(
    (tx) => _srs.countDueExercises(tx, bankId, now.microsecondsSinceEpoch, type),
  );

  Future<int> countBankNewExercises(LearningBankId bankId, String? type) =>
      database.readTransaction((tx) => _srs.countNewExercises(tx, bankId, type));

  Future<Map<String, ({int notStarted, int started, int mastered})>>
  countBankProgressByType(LearningBankId bankId) =>
      database.readTransaction((tx) => _srs.countProgressByType(tx, bankId));

  Future<void> saveBankExercise(Exercise exercise) async {
    await database.writeTransaction((tx) => saveBankExerciseInTransaction(tx, exercise));
    exercise.newHistoryEntry.clear();
  }

  Future<void> saveBankExerciseInTransaction(
    sqlite.SqliteWriteContext tx,
    Exercise exercise,
  ) async {
    final progress = await _progress.getById(tx, exercise.id);
    if (progress == null || progress.exerciseId != exercise.editorialId) {
      throw StateError('Exercise does not match its persisted progression');
    }
    await _srs.update(tx, exercise.id, exercise.srsState);
    if (exercise is SentenceExercise) {
      for (final sentence in exercise.sentences.sentences) {
        await _sentenceProgress.upsert(
          tx,
          SentenceInstanceProgressId((exercise.id, sentence.id)),
          sentence.state,
        );
      }
    }
    await _bankHistory.insertAll(
      tx,
      exercise.newHistoryEntry.map(ExerciseHistoryMapper.toBankHistory).toList(),
    );
  }

  Future<void> resetBankProgress(ExerciseProgressId id) {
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

  Future<Map<String, ({int notStarted, int started, int mastered})>>
  countProgressByType() => _exerciseDao.countProgressByType();

  Future<int> createWordExercise(int contentId) async {
    return await _exerciseDao.insert(WordExerciseMapper.newWordExercise(contentId));
  }

  Future<int> createSentenceExercise(int sentenceGroupId, int trainingCount) async {
    final sentenceGroup = await _sentencesDao.getById(sentenceGroupId);
    if (sentenceGroup == null) {
      throw StateError('Missing SentenceGroup with id $sentenceGroupId');
    }
    if (sentenceGroup.sentenceInstances.isEmpty) {
      throw ArgumentError('A SentenceExercise requires at least one sentence');
    }
    return await _exerciseDao.insert(
      SentenceExerciseMapper.newSentenceExercise(sentenceGroupId, trainingCount),
    );
  }

  Future<int> createCharacterExercise(int contentId, {int trainingCountMax = 0}) =>
      _exerciseDao.insert(
        CharacterExerciseMapper.newCharacterExercise(
          contentId,
          trainingCountMax: trainingCountMax,
        ),
      );

  Future<Exercise?> getById(int id) async {
    final ExercisePersistence? persistence = await _exerciseDao.getById(id);

    if (persistence == null) return null;

    final hasHistory = await _historyDao.hasHistory(persistence.id!);

    return _toDomain(persistence, hasHistory);
  }

  Future<List<Exercise>> getDueExercises(DateTime now, int count, String? type) async {
    final persistenceExercises = await _exerciseDao.getDueExercises(
      now.microsecondsSinceEpoch,
      count,
      type,
    );

    final exercises = <Exercise>[];

    for (final persistence in persistenceExercises) {
      final hasHistory = await _historyDao.hasHistory(persistence.id!);
      exercises.add(await _toDomain(persistence, hasHistory));
    }

    return exercises;
  }

  Future<List<Exercise>> getNewExercises(int count, String? type) async {
    final persistenceExercises = await _exerciseDao.getNewExercises(count, type);

    final exercises = <Exercise>[];

    for (final persistence in persistenceExercises) {
      exercises.add(await _toDomain(persistence, false));
    }

    return exercises;
  }

  Future<int> countDueExercises(DateTime now, String? type) {
    return _exerciseDao.countDueExercises(now.microsecondsSinceEpoch, type);
  }

  Future<int> countNewExercises(String? type) {
    return _exerciseDao.countNewExercises(type);
  }

  /// Atomically stores scheduling, sentence progress, and pending history.
  Future<void> save(Exercise exercise) async {
    await database.writeTransaction((txn) => saveInTransaction(txn, exercise));
    exercise.newHistoryEntry.clear();
  }

  /// Stores an exercise inside a transaction coordinated by another repository.
  Future<void> saveInTransaction(sqlite.SqliteWriteContext txn, Exercise exercise) async {
    ExercisePersistence persistence;
    switch (exercise) {
      case WordExercise word:
        persistence = WordExerciseMapper.wordToPersistence(word);
        break;
      case SentenceExercise sentence:
        persistence = SentenceExerciseMapper.sentenceToPersistence(sentence);
        final group = SentenceMapper.toPersistence(sentence.sentences);
        await _sentencesDao.updateSentencesState(txn, group);
        break;
      case CharacterExercise character:
        persistence = CharacterExerciseMapper.characterToPersistence(character);
        break;
      default:
        throw StateError("Unknown Exercise type");
    }

    if (persistence.id == null) {
      throw ArgumentError("Cannot update an entity that doesn't have an id");
    }

    await _exerciseDao.updateSrsState(txn, persistence.id!, persistence.srsState);

    await _historyDao.insertAll(
      txn,
      exercise.newHistoryEntry
          .map((entry) => ExerciseHistoryMapper.toPersistence(entry))
          .toList(),
    );
  }

  Future<void> delete(int exerciseId) async {
    await _exerciseDao.delete(exerciseId);
  }

  /// Restores an exercise and its sentences to their initial learning state.
  Future<void> resetProgress(int exerciseId) async {
    final exercise = await _exerciseDao.getById(exerciseId);
    if (exercise == null) {
      throw StateError("Missing Exercise with id $exerciseId");
    }
    await database.writeTransaction((txn) async {
      ExercisePersistence resetExercise;
      switch (exercise) {
        case WordExercisePersistence word:
          resetExercise = WordExerciseMapper.newWordExercise(
            word.contentId,
            id: exerciseId,
          );
          break;
        case SentenceExercisePersistence sentence:
          resetExercise = SentenceExerciseMapper.newSentenceExercise(
            sentence.sentenceGroupId,
            sentence.trainingCountMax,
            id: exerciseId,
          );
          final group = await _sentencesDao.getByIdInTransaction(
            txn,
            sentence.sentenceGroupId,
          );
          if (group == null) {
            throw StateError("Missing SentenceGroup for sentenceExercise");
          }
          await _sentencesDao.update(txn, SentenceMapper.resetGroupProgress(group));
          break;
        case CharacterExercisePersistence character:
          resetExercise = CharacterExerciseMapper.newCharacterExercise(
            character.contentId,
            trainingCountMax: character.trainingCountMax,
            id: exerciseId,
          );
          break;
      }

      await _historyDao.deleteAll(txn, exerciseId);
      await _exerciseDao.update(txn, resetExercise);
    });
  }

  Future<Exercise> _toDomain(ExercisePersistence persistence, bool hasHistory) async {
    switch (persistence) {
      case WordExercisePersistence word:
        return WordExerciseMapper.wordToDomain(word, hasHistory);

      case SentenceExercisePersistence sentence:
        final sentencesPersistence = await _sentencesDao.getById(
          sentence.sentenceGroupId,
        );

        if (sentencesPersistence == null) {
          throw StateError(
            'Missing sentence group ${sentence.sentenceGroupId} '
            'for exercise ${sentence.id}',
          );
        }

        final sentences = SentenceMapper.toDomain(sentencesPersistence);

        return SentenceExerciseMapper.sentenceToDomain(sentence, hasHistory, sentences);
      case CharacterExercisePersistence character:
        return CharacterExerciseMapper.characterToDomain(character, hasHistory);
    }
  }
}
