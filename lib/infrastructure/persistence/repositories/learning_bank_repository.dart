import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_entity_identity.dart';
import 'package:psitta/domain/srs/srs_state.dart';
import 'package:psitta/infrastructure/persistence/dao/exercise_progress_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/srs_state_dao.dart';
import 'package:psitta/domain/learning_bank/learning_bank.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_change_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_commit_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/learning_bank_dao.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Loads editorial snapshots independently of learner progression.
final class LearningBankRepository {
  final sqlite.SqliteDatabase database;
  final _commits = BankCommitDao();
  final _changes = BankChangeDao();
  final _banks = LearningBankDao();

  LearningBankRepository(this.database);

  /// v0.3 supports exactly one installed bank. Never assume its local row ID.
  Future<LearningBank> requireSingleBank() {
    return database.readTransaction((tx) async {
      final banks = await _banks.getAll(tx);
      if (banks.length != 1) {
        throw StateError('Expected exactly one installed learning bank');
      }
      return banks.single;
    });
  }

  Future<BankState?> getState(LearningBankId id) {
    return database.readTransaction((tx) async {
      final bank = await _banks.getById(tx, id);
      if (bank == null) return null;
      return getStateAt(tx, bank.headCommitUid);
    });
  }

  /// Uses the caller's read context so reconstruction shares the same snapshot.
  Future<BankState> getStateAt(sqlite.SqliteReadContext tx, CommitUid head) async {
    final ancestry = await _commits.getAncestry(tx, head);
    return BankState.build(ancestry.reversed, (uid) => _changes.getByCommit(tx, uid));
  }

  /// Persists a complete commit after validating its effective editorial state.
  /// The caller owns the transaction.
  Future<void> insertCommit(
    sqlite.SqliteWriteContext tx, {
    required BankCommit commit,
    required Iterable<BankChange> changes,
  }) async {
    final ordered = changes.toList()
      ..sort((a, b) => a.ref.changeId.compareTo(b.ref.changeId));
    await _validateSnapshot(tx, commit, ordered);
    await _commits.insert(tx, commit);
    await _changes.insertAll(tx, ordered);
  }

  Future<void> appendChanges(
    sqlite.SqliteWriteContext tx,
    CommitUid uid,
    Iterable<BankChange> changes,
  ) async {
    final commit = await _commits.getById(tx, uid);
    if (commit == null) throw StateError('Missing bank commit: $uid');
    commit.ensureCanBeEdited();
    final additions = changes.toList();
    await _validateSnapshot(tx, commit, [
      ...await _changes.getByCommit(tx, uid),
      ...additions,
    ]);
    await _changes.insertAll(tx, additions);
  }

  Future<void> deleteChange(sqlite.SqliteWriteContext tx, BankChangeRef ref) async {
    final commit = await _commits.getById(tx, ref.commitUid);
    if (commit == null) throw StateError('Missing bank commit: ${ref.commitUid}');
    commit.ensureCanBeEdited();
    final remaining = (await _changes.getByCommit(
      tx,
      ref.commitUid,
    )).where((change) => change.ref != ref);
    await _validateSnapshot(tx, commit, remaining);
    await _changes.delete(tx, ref);
  }

  Future<BankState> _validateSnapshot(
    sqlite.SqliteReadContext tx,
    BankCommit commit,
    Iterable<BankChange> changes,
  ) async {
    final parent = commit.parentUid;
    final ancestry = parent == null
        ? <BankCommit>[]
        : await _commits.getAncestry(tx, parent);
    final ordered = changes.toList()
      ..sort((a, b) => a.ref.changeId.compareTo(b.ref.changeId));
    return BankState.build([...ancestry.reversed, commit], (uid) async {
      if (uid == commit.uid) return ordered;
      return _changes.getByCommit(tx, uid);
    });
  }

  /// Installs the official frozen root with fresh local progress atomically.
  /// Intended for the target schema; migration can reuse the transaction API.
  Future<LearningBankId> installRoot({
    required BankCommit commit,
    required Iterable<BankChange> changes,
  }) => database.writeTransaction(
    (tx) => installRootInTransaction(tx, commit: commit, changes: changes),
  );

  Future<LearningBankId> installRootInTransaction(
    sqlite.SqliteWriteContext tx, {
    required BankCommit commit,
    required Iterable<BankChange> changes,
  }) async {
    if (commit.parentUid != null || !commit.isFrozen) {
      throw ArgumentError('Installation requires a frozen root commit');
    }
    if ((await _banks.getAll(tx)).isNotEmpty) {
      throw StateError('A learning bank is already installed');
    }
    final ordered = changes.toList()
      ..sort((a, b) => a.ref.changeId.compareTo(b.ref.changeId));
    final state = await _validateSnapshot(tx, commit, ordered);
    await _commits.insert(tx, commit);
    await _changes.insertAll(tx, ordered);
    final bankId = await _banks.insert(tx, commit.uid);
    final progressDao = ExerciseProgressDao();
    final srsColumns = await tx.getAll('PRAGMA table_info(srs_state)');
    final hasLegacyExerciseId = srsColumns.any((column) => column['name'] == 'exercise_id');
    for (final entry in state.activeEntities.entries) {
      if (entry.key is! ExerciseIdentity) continue;
      final progressId = await progressDao.insert(
        tx,
        bankId,
        ExerciseId(entry.value.value),
      );
      if (hasLegacyExerciseId) {
        // During the v0.3 transition, srs_state still has its legacy
        // exercise_id primary key. Link that freshly imported row to the new
        // progress identity instead of inserting a second SRS row.
        final linked = await tx.execute(
          '''
          UPDATE srs_state SET exercise_progress_id = ?
          WHERE exercise_id = ?
          RETURNING exercise_progress_id
          ''',
          [progressId.value, entry.key.value],
        );
        if (linked.length != 1) {
          throw StateError(
            'Missing initial SRS row for exercise ${entry.key.value}',
          );
        }
      } else {
        await SrsStateDao().insert(tx, progressId, SRSState(exerciseId: progressId));
      }
    }
    return bankId;
  }
}
