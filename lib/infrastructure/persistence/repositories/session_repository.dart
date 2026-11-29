import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_session_result_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_session_exercise_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/exercise_progress_dao.dart';
import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/domain/exercise/exercise.dart';
import 'package:psitta/domain/exercise/character_exercise.dart';
import 'package:psitta/domain/exercise/sentence_exercise.dart';
import 'package:psitta/domain/exercise/word_exercise.dart';
import 'package:psitta/domain/sessions/session.dart';
import 'package:psitta/infrastructure/persistence/dao/exercise_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/sentence_group_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/session_exercise_dao.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_repository.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/srs_state_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/sentence_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/session/session_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/models/exercise/exercise_persistence.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

import 'package:psitta/infrastructure/persistence/dao/session_result_dao.dart';
import 'package:psitta/infrastructure/persistence/mappers/session/session_result_mapper.dart';

import 'package:psitta/utils/conversion/time_conversion.dart';

/// Persists session results and resumable exercise snapshots as one aggregate.
class SessionRepository {
  final sqlite.SqliteDatabase database;

  final SessionResultDao _sessionResultDao;
  final SessionExerciseDao _sessionExerciseDao;
  final ExerciseDao _exerciseDao;
  final SentenceGroupDao _sentencesDao;
  final ExerciseRepository _exerciseRepository;

  SessionRepository(this.database, {required ExerciseRepository exerciseRepository})
    : _exerciseRepository = exerciseRepository,
      _sessionResultDao = SessionResultDao(database),
      _sessionExerciseDao = SessionExerciseDao(database),
      _exerciseDao = ExerciseDao(database),
      _sentencesDao = SentenceGroupDao(database);

  final _bankResults = BankSessionResultDao();
  final _bankSnapshots = BankSessionExerciseDao();

  Future<void> _validateBankResumes(
    sqlite.SqliteReadContext tx,
    SessionResult result,
    List<ExerciseResume> resumes,
  ) async {
    final bank = result.bankId;
    if (bank == null || result.commitUid == null) {
      throw ArgumentError('Missing session bank context');
    }
    for (final resume in resumes) {
      final progress = await ExerciseProgressDao().getById(tx, resume.exerciseId);
      if (progress == null || progress.bankId != bank) {
        throw StateError('Session contains progression from another bank');
      }
    }
  }

  Future<SessionResultId> saveBankSession(Session session) {
    return database.writeTransaction((tx) async {
      final resumes = session.getResumeList();
      await _validateBankResumes(tx, session.intermediateResult, resumes);
      final id = await _bankResults.insert(tx, session.intermediateResult);
      await _bankSnapshots.insertAll(tx, id, resumes);
      return id;
    });
  }

  Future<List<SessionResult>> getAllActiveBankSessionResults() {
    return database.readTransaction((tx) async {
      final results = <SessionResult>[];
      for (final id in await _bankSnapshots.getAllSessionId(tx)) {
        final result = await _bankResults.getById(tx, id);
        if (result == null) throw StateError('Missing session: $id');
        results.add(result);
      }
      return results;
    });
  }

  Future<Map<ExerciseStatus, int>> countActiveBankSessionExercisesByStatus(
    SessionResultId id,
  ) {
    return database.readTransaction((tx) async {
      final counts = await _bankSnapshots.countByStatus(tx, id);
      return Map.unmodifiable({
        for (final count in counts)
          ExerciseStatus.fromCode(count.statusCode): count.exerciseCount,
      });
    });
  }

  Future<Session> getActiveBankSession(SessionResult result, SRSConfig config) {
    return database.readTransaction((tx) async {
      final id = result.id;
      final bank = result.bankId;
      final commit = result.commitUid;
      if (id == null || bank == null || commit == null) {
        throw ArgumentError('Missing persisted session context');
      }
      final state = await LearningBankRepository(database).getStateAt(tx, commit);
      final resumes = await _bankSnapshots.getAll(tx, id);
      final exercises = [
        for (final resume in resumes)
          await _exerciseRepository.getByProgressIdInTransaction(
            tx,
            resume.exerciseId,
            bank,
            state,
            resume: resume,
          ),
      ];
      return Session(
        exercises: exercises,
        sessionType: result.sessionType,
        config: config,
        existingSessionResult: result,
      );
    });
  }

  Future<void> _replaceBankSnapshot(
    sqlite.SqliteWriteContext tx,
    Session session,
  ) async {
    final result = session.intermediateResult;
    final id = result.id;
    if (id == null) throw ArgumentError('Session has no ID');
    final resumes = result.endAt == null ? session.getResumeList() : <ExerciseResume>[];
    await _validateBankResumes(tx, result, resumes);
    await _bankResults.update(tx, result);
    await _bankSnapshots.deleteAll(tx, id);
    await _bankSnapshots.insertAll(tx, id, resumes);
  }

  Future<void> updateBankSession(Session session) =>
      database.writeTransaction((tx) => _replaceBankSnapshot(tx, session));

  Future<void> saveBankAnswerProgress(Session session, Exercise exercise) async {
    await database.writeTransaction((tx) async {
      final progress = await ExerciseProgressDao().getById(tx, exercise.id);
      if (progress == null || progress.bankId != session.intermediateResult.bankId) {
        throw StateError('Answered exercise belongs to another bank');
      }
      await _exerciseRepository.saveBankExerciseInTransaction(tx, exercise);
      await _replaceBankSnapshot(tx, session);
    });
    exercise.newHistoryEntry.clear();
  }

  Future<void> deleteBankSessionResult(SessionResultId id) =>
      database.writeTransaction((tx) => _bankResults.delete(tx, id));

  Future<void> completeBankSession(Session session) {
    return database.writeTransaction((tx) async {
      final result = session.intermediateResult;
      final id = result.id;
      if (id == null) throw ArgumentError('Session has no ID');
      await _bankResults.update(tx, result);
      await _bankSnapshots.deleteAll(tx, id);
    });
  }

  Future<List<SessionResult>> getBankList({
    DateTime? startedDate,
    DateTime? endDate,
    bool completedOnly = false,
  }) => database.readTransaction(
    (tx) => _bankResults.getList(
      tx,
      startDate: toIsoUtc(startedDate),
      endDate: toIsoUtc(endDate),
      completedOnly: completedOnly,
    ),
  );

  /// Inserts a new session result and its resumable exercise snapshot.
  Future<int> save(Session session) async {
    return database.writeTransaction((txn) async {
      final sessionResultPersistence = SessionResultMapper.toPersistence(
        session.intermediateResult,
      );

      final sessionResultId = await _sessionResultDao.insert(
        sessionResultPersistence,
        txn,
      );

      final exerciseResumes = session
          .getResumeList()
          .map(SessionExerciseMapper.toPersistence)
          .toList();

      await _sessionExerciseDao.insertAll(sessionResultId, exerciseResumes, txn);

      return sessionResultId;
    });
  }

  /// Returns results that still have an active exercise snapshot.
  Future<List<SessionResult>> getAllActiveSessionResult() async {
    final activeSessionId = await _sessionExerciseDao.getAllSessionId();

    final allSessionResult = <SessionResult>[];

    for (final sessionId in activeSessionId) {
      final sessionResult = await _sessionResultDao.getById(sessionId);

      final sessionResultDomain = SessionResultMapper.toDomain(sessionResult!);
      allSessionResult.add(sessionResultDomain);
    }
    return allSessionResult;
  }

  /// Counts the persisted exercise snapshots of an active session by status.
  Future<Map<ExerciseStatus, int>> countActiveSessionExercisesByStatus(
    int sessionResultId,
  ) async {
    final persistenceCounts = await _sessionExerciseDao.countByStatus(sessionResultId);

    return Map.unmodifiable({
      for (final count in persistenceCounts)
        ExerciseStatus.fromCode(count.statusCode): count.exerciseCount,
    });
  }

  /// Rebuilds an unfinished session from its result and exercise snapshots.
  Future<Session> getActiveSession(SessionResult sessionResult, SRSConfig config) async {
    final sessionResultId = sessionResult.id!.value;

    final sessionExercisesPercistence = await _sessionExerciseDao.getAll(sessionResultId);
    final sessionExercisesDomain = sessionExercisesPercistence
        .map(SessionExerciseMapper.toDomain)
        .toList();

    final List<Exercise> exercises = [];
    for (final ExerciseResume sessionExercise in sessionExercisesDomain) {
      final exercisePersistence = await _exerciseDao.getById(
        sessionExercise.exerciseId.value,
      );
      exercises.add(await _toDomain(exercisePersistence!, sessionExercise));
    }
    return Session(
      exercises: exercises,
      sessionType: sessionResult.sessionType,
      config: config,
      existingSessionResult: sessionResult,
    );
  }

  Future<Exercise> _toDomain(
    ExercisePersistence persistence,
    ExerciseResume resume,
  ) async {
    switch (persistence) {
      case WordExercisePersistence word:
        return WordExercise(
          contentId: word.contentId,
          id: ExerciseProgressId(word.id!),
          status: resume.status,
          srsState: SRSStateMapper.toDomainSrsState(word.srsState, exerciseId: word.id!),
        );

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

        return SentenceExercise(
          sentences: sentences,
          trainingCountMax: sentence.trainingCountMax,
          trainingCount: resume.trainingCount,
          id: ExerciseProgressId(sentence.id!),
          status: resume.status,
          srsState: SRSStateMapper.toDomainSrsState(
            sentence.srsState,
            exerciseId: sentence.id!,
          ),
        );
      case CharacterExercisePersistence character:
        return CharacterExercise(
          contentId: character.contentId,
          trainingCountMax: character.trainingCountMax,
          trainingCount: resume.trainingCount,
          id: ExerciseProgressId(character.id!),
          status: resume.status,
          srsState: SRSStateMapper.toDomainSrsState(
            character.srsState,
            exerciseId: character.id!,
          ),
        );
    }
  }

  /// Replaces the persisted result and snapshot of an unfinished session.
  Future<void> update(Session session) async {
    final sessionResult = session.intermediateResult;

    if (sessionResult.id == null) {
      throw ArgumentError('Cannot update a Session whose SessionResult has no id');
    }

    final sessionResultId = sessionResult.id!.value;

    await database.writeTransaction((txn) async {
      final sessionResultPersistence = SessionResultMapper.toPersistence(sessionResult);

      await _sessionResultDao.update(sessionResultPersistence, txn);

      final exerciseResumes = session
          .getResumeList()
          .map(SessionExerciseMapper.toPersistence)
          .toList();

      await _sessionExerciseDao.deleteAll(sessionResultId, txn);

      await _sessionExerciseDao.insertAll(sessionResultId, exerciseResumes, txn);
    });
  }

  /// Atomically stores an answered exercise and the resulting session state.
  Future<void> saveAnswerProgress(Session session, Exercise answeredExercise) async {
    final sessionResult = session.intermediateResult;

    if (sessionResult.id == null) {
      throw ArgumentError('Cannot update a Session whose SessionResult has no id');
    }

    final sessionResultId = sessionResult.id!.value;

    await database.writeTransaction((txn) async {
      await _exerciseRepository.saveInTransaction(txn, answeredExercise);

      final sessionResultPersistence = SessionResultMapper.toPersistence(sessionResult);
      await _sessionResultDao.update(sessionResultPersistence, txn);

      await _sessionExerciseDao.deleteAll(sessionResultId, txn);
      if (sessionResult.endAt == null) {
        final exerciseResumes = session
            .getResumeList()
            .map(SessionExerciseMapper.toPersistence)
            .toList();
        await _sessionExerciseDao.insertAll(sessionResultId, exerciseResumes, txn);
      }
    });

    answeredExercise.newHistoryEntry.clear();
  }

  Future<void> deleteSessionResult(int sessionResultId) {
    return _sessionResultDao.delete(sessionResultId);
  }

  /// Stores the final result and removes its resumable exercise snapshot.
  Future<void> completeSession(Session session) {
    final sessionResult = session.intermediateResult;
    if (sessionResult.id == null) {
      throw ArgumentError('Cannot update a Session whose SessionResult has no id');
    }

    final sessionResultId = sessionResult.id!.value;

    return database.writeTransaction((txn) async {
      final sessionResultPersistence = SessionResultMapper.toPersistence(sessionResult);

      await _sessionResultDao.update(sessionResultPersistence, txn);

      return _sessionExerciseDao.deleteAll(sessionResultId, txn);
    });
  }

  Future<List<SessionResult>> getList({
    DateTime? startedDate,
    DateTime? endDate,
    bool completedOnly = false,
  }) async {
    final persistenceList = await _sessionResultDao.getList(
      startDate: toIsoUtc(startedDate),
      endDate: toIsoUtc(endDate),
      completedOnly: completedOnly,
    );

    return persistenceList.map(SessionResultMapper.toDomain).toList();
  }
}
