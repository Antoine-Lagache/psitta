import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_session_result_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_session_exercise_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/exercise_progress_dao.dart';
import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/domain/exercise/exercise.dart';
import 'package:psitta/domain/sessions/session.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_repository.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;


import 'package:psitta/utils/conversion/time_conversion.dart';

/// Persists session results and resumable exercise snapshots as one aggregate.
class SessionRepository {
  final sqlite.SqliteDatabase database;

  final ExerciseRepository _exerciseRepository;

  SessionRepository(this.database, {required ExerciseRepository exerciseRepository})
    : _exerciseRepository = exerciseRepository;

  final _bankResults = BankSessionResultDao();
  final _bankSnapshots = BankSessionExerciseDao();

  Future<void> _validateResumes(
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

  Future<SessionResultId> save(Session session) {
    return database.writeTransaction((tx) async {
      final resumes = session.getResumeList();
      await _validateResumes(tx, session.intermediateResult, resumes);
      final id = await _bankResults.insert(tx, session.intermediateResult);
      await _bankSnapshots.insertAll(tx, id, resumes);
      return id;
    });
  }

  Future<List<SessionResult>> getAllActiveSessionResult() {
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

  Future<Map<ExerciseStatus, int>> countActiveSessionExercisesByStatus(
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

  Future<Session> getActiveSession(SessionResult result, SRSConfig config) {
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
          await _exerciseRepository.getByIdInTransaction(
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

  Future<void> _replaceSnapshot(
    sqlite.SqliteWriteContext tx,
    Session session,
  ) async {
    final result = session.intermediateResult;
    final id = result.id;
    if (id == null) throw ArgumentError('Session has no ID');
    final resumes = result.endAt == null ? session.getResumeList() : <ExerciseResume>[];
    await _validateResumes(tx, result, resumes);
    await _bankResults.update(tx, result);
    await _bankSnapshots.deleteAll(tx, id);
    await _bankSnapshots.insertAll(tx, id, resumes);
  }

  Future<void> update(Session session) =>
      database.writeTransaction((tx) => _replaceSnapshot(tx, session));

  Future<void> saveAnswerProgress(Session session, Exercise exercise) async {
    await database.writeTransaction((tx) async {
      final progress = await ExerciseProgressDao().getById(tx, exercise.id);
      if (progress == null || progress.bankId != session.intermediateResult.bankId) {
        throw StateError('Answered exercise belongs to another bank');
      }
      await _exerciseRepository.saveInTransaction(tx, exercise);
      await _replaceSnapshot(tx, session);
    });
    exercise.newHistoryEntry.clear();
  }

  Future<void> deleteSessionResult(SessionResultId id) =>
      database.writeTransaction((tx) => _bankResults.delete(tx, id));

  Future<void> completeSession(Session session) {
    return database.writeTransaction((tx) async {
      final result = session.intermediateResult;
      final id = result.id;
      if (id == null) throw ArgumentError('Session has no ID');
      await _bankResults.update(tx, result);
      await _bankSnapshots.deleteAll(tx, id);
    });
  }

  Future<List<SessionResult>> getList({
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

}
