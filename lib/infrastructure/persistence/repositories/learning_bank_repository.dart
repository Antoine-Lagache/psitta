import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_entity_identity.dart';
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
  ///
  /// A frozen commit and its ancestors can no longer change, so their state is
  /// built once per database connection. Reconstruction reads and decodes every
  /// change of the bank, which is too slow to repeat for each setting or
  /// session lookup. An unfrozen draft is applied on top of its cached parent.
  Future<BankState> getStateAt(sqlite.SqliteReadContext tx, CommitUid head) async {
    final cache = _frozenStates[database] ??= {};
    final cached = cache[head];
    if (cached != null) return cached;
    final ancestry = await _commits.getAncestry(tx, head);
    final drafts = ancestry.takeWhile((commit) => !commit.isFrozen).toList();
    if (drafts.length == ancestry.length) {
      // No frozen commit to cache, as in some test fixtures.
      return BankState.build(ancestry.reversed, (uid) => _changes.getByCommit(tx, uid));
    }
    final frozenHead = ancestry[drafts.length].uid;
    final frozen = cache[frozenHead] ??= await BankState.build(
      ancestry.skip(drafts.length).toList().reversed,
      (uid) => _changes.getByCommit(tx, uid),
    );
    if (drafts.isEmpty) return frozen;
    return frozen.extend(drafts.reversed, (uid) => _changes.getByCommit(tx, uid));
  }

  static final _frozenStates = Expando<Map<CommitUid, BankState>>();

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
    final ordered = changes.toList()
      ..sort((a, b) => a.ref.changeId.compareTo(b.ref.changeId));
    Future<Iterable<BankChange>> load(CommitUid uid) async {
      if (uid == commit.uid) return ordered;
      return _changes.getByCommit(tx, uid);
    }

    if (parent == null) return BankState.build([commit], load);
    return (await getStateAt(tx, parent)).extend([commit], load);
  }

  /// Installs the official frozen root with fresh local progress atomically.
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
    final progressIds = await ExerciseProgressDao().insertAll(tx, bankId, [
      for (final entry in state.activeEntities.entries)
        if (entry.key is ExerciseIdentity) ExerciseId(entry.value.value),
    ]);
    await SrsStateDao().insertNew(tx, progressIds);
    return bankId;
  }
}
