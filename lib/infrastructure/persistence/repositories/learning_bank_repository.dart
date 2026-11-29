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
}
