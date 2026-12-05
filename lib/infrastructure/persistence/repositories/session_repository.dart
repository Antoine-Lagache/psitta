import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_entity_identity.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_commit_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/learning_bank_dao.dart';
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
    if (!await _isInBankLineage(tx, result)) {
      throw StateError('Session must use a commit of the installed bank');
    }
    final state = await LearningBankRepository(database).getStateAt(tx, result.commitUid);
    final activeExercises = state.activeEntities.entries
        .where((entry) => entry.key is ExerciseIdentity)
        .map((entry) => entry.value.value)
        .toSet();
    for (final resume in resumes) {
      final progress = await ExerciseProgressDao().getById(tx, resume.exerciseId);
      if (progress == null || progress.bankId != bank) {
        throw StateError('Session contains progression from another bank');
      }
      if (!activeExercises.contains(progress.exerciseId.value)) {
        throw StateError('Session progression is not active at its recorded commit');
      }
    }
  }

  /// A session keeps the commit it started on. Only settings can change after
  /// the bank root in 0.3, so any commit of the head's lineage still holds the
  /// session's exercises.
  Future<bool> _isInBankLineage(sqlite.SqliteReadContext tx, SessionResult result) async {
    final bank = await LearningBankDao().getById(tx, result.bankId);
    if (bank == null) return false;
    final lineage = await BankCommitDao().getAncestry(tx, bank.headCommitUid);
    return lineage.any((commit) => commit.uid == result.commitUid);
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
      if (id == null) {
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
        bankId: bank,
        commitUid: commit,
        existingSessionResult: result,
      );
    });
  }

  Future<void> _replaceSnapshot(sqlite.SqliteWriteContext tx, Session session) async {
    final result = session.intermediateResult;
    final id = result.id;
    if (id == null) throw ArgumentError('Session has no ID');
    // The original exercise set was validated when the session was saved.
    final stored = await _bankSnapshots.getAll(tx, id);
    final current = session.getResumeList();
    final storedIds = stored.map((resume) => resume.exerciseId).toSet();
    final currentIds = current.map((resume) => resume.exerciseId).toSet();
    if (storedIds.length != current.length ||
        currentIds.length != current.length ||
        !storedIds.containsAll(currentIds)) {
      throw StateError('Cannot change the exercise set of a persisted session');
    }
    if (!await _isInBankLineage(tx, result)) {
      throw StateError('Session commit is no longer in the bank lineage');
    }
    final resumes = result.endAt == null ? current : <ExerciseResume>[];
    await _bankResults.update(tx, result);
    await _bankSnapshots.deleteAll(tx, id);
    await _bankSnapshots.insertAll(tx, id, resumes);
  }

  Future<void> update(Session session) =>
      database.writeTransaction((tx) => _replaceSnapshot(tx, session));

  Future<void> saveAnswerProgress(Session session, Exercise exercise) async {
    await database.writeTransaction((tx) async {
      if (!session.getResumeList().any((resume) => resume.exerciseId == exercise.id)) {
        throw ArgumentError('Answered exercise is not in this session');
      }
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
