import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/bank_entity_identity.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/domain/learning_bank/learning_bank.dart';
import 'package:psitta/domain/learning_bank/session_profile.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_change_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_commit_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/learning_bank_dao.dart';
import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Reads and edits the session profiles of the installed bank.
///
/// Profiles are bank changes. The first edit creates an unfrozen child commit
/// of the bank head and moves the head to it; later edits replace the edited
/// entity's change in that draft. The draft is never deleted: sessions may
/// reference it.
final class SessionProfileRepository {
  final sqlite.SqliteDatabase database;
  final _banks = LearningBankDao();
  final _commits = BankCommitDao();
  final _changes = BankChangeDao();

  SessionProfileRepository(this.database);

  LearningBankRepository get _bankRepository => LearningBankRepository(database);

  Future<SessionProfiles> getProfiles() => database.readTransaction((tx) async {
    final bank = await _singleBank(tx);
    return _read(tx, await _bankRepository.getStateAt(tx, bank.headCommitUid));
  });

  /// Makes [profileId] the profile applied to future sessions.
  Future<void> selectProfile(String profileId) =>
      database.writeTransaction((tx) => selectProfileInTransaction(tx, profileId));

  Future<void> selectProfileInTransaction(
    sqlite.SqliteWriteContext tx,
    String profileId,
  ) async {
    final bank = await _singleBank(tx);
    final state = await _bankRepository.getStateAt(tx, bank.headCommitUid);
    final list = await _readList(tx, state);
    if (list.activeProfileId == profileId) return;
    await _put(
      tx,
      bank,
      const SessionProfileListIdentity(),
      'session profile list',
      list.withActive(profileId).toPayload(),
    );
  }

  /// Replaces the values of the custom profile, the only editable one in 0.3.
  Future<void> updateCustom(SessionProfileValues values) =>
      database.writeTransaction((tx) => updateCustomInTransaction(tx, values));

  Future<void> updateCustomInTransaction(
    sqlite.SqliteWriteContext tx,
    SessionProfileValues values,
  ) async {
    final bank = await _singleBank(tx);
    final state = await _bankRepository.getStateAt(tx, bank.headCommitUid);
    final custom = (await _read(tx, state)).byId(SessionProfile.customId);
    if (custom == null) throw StateError('The bank has no custom profile');
    await _put(
      tx,
      bank,
      const SessionProfileIdentity(SessionProfile.customId),
      'session profile',
      custom.withValues(values).toPayload(),
    );
  }

  /// Restores the custom profile values inherited from the frozen commits.
  /// The active profile is kept.
  Future<void> resetCustom() => database.writeTransaction((tx) async {
    final bank = await _singleBank(tx);
    final head = await _commits.getById(tx, bank.headCommitUid);
    if (head == null || head.isFrozen) return;
    final local = await _findInDraft(
      tx,
      head.uid,
      const SessionProfileIdentity(SessionProfile.customId),
    );
    if (local != null) await _bankRepository.deleteChange(tx, local.ref);
  });

  Future<LearningBank> _singleBank(sqlite.SqliteReadContext tx) async {
    final banks = await _banks.getAll(tx);
    if (banks.length != 1) {
      throw StateError('Expected exactly one installed learning bank');
    }
    return banks.single;
  }

  Future<SessionProfileList> _readList(
    sqlite.SqliteReadContext tx,
    BankState state,
  ) async {
    final ref = state.activeEntities[const SessionProfileListIdentity()];
    if (ref == null) throw StateError('The bank defines no session profiles');
    return SessionProfileList.fromPayload((await _load(tx, ref)).payload);
  }

  Future<SessionProfiles> _read(sqlite.SqliteReadContext tx, BankState state) async {
    final list = await _readList(tx, state);
    final frozen = {
      for (final commit in state.commits)
        if (commit.isFrozen) commit.uid,
    };
    final profiles = <SessionProfile>[];
    final modified = <String>{};
    for (final id in list.profileIds) {
      final ref = state.activeEntities[SessionProfileIdentity(id)];
      if (ref == null) throw StateError('Missing session profile: $id');
      profiles.add(SessionProfile.fromPayload((await _load(tx, ref)).payload));
      if (!frozen.contains(ref.commitUid)) modified.add(id);
    }
    return SessionProfiles(
      profiles: profiles,
      activeProfileId: list.activeProfileId,
      locallyModifiedIds: modified,
    );
  }

  Future<BankChange> _load(sqlite.SqliteReadContext tx, BankChangeRef ref) async {
    final change = await _changes.getById(tx, ref);
    if (change == null) throw StateError('Missing bank change: $ref');
    return change;
  }

  /// Writes the complete [payload] of an existing entity into the draft.
  Future<void> _put(
    sqlite.SqliteWriteContext tx,
    LearningBank bank,
    BankEntityIdentity<Object?> identity,
    String entityType,
    Map<String, Object?> payload,
  ) async {
    final draft = await _ensureDraft(tx, bank);
    final local = await _findInDraft(tx, draft, identity);
    final BankChangeRef? previous;
    if (local != null) {
      previous = local.previousChangeRef;
      await _bankRepository.deleteChange(tx, local.ref);
    } else {
      final state = await _bankRepository.getStateAt(tx, draft);
      previous = state.activeEntities[identity];
      if (previous == null) throw StateError('Missing bank entity: ${identity.value}');
    }
    final existing = await _changes.getByCommit(tx, draft);
    final nextId = existing.isEmpty ? 0 : existing.last.ref.changeId + 1;
    await _bankRepository.appendChanges(tx, draft, [
      BankChange(
        ref: BankChangeRef(commitUid: draft, changeId: nextId),
        previousChangeRef: previous,
        changeType: 'update $entityType',
        payload: payload,
      ),
    ]);
  }

  Future<CommitUid> _ensureDraft(sqlite.SqliteWriteContext tx, LearningBank bank) async {
    final head = await _commits.getById(tx, bank.headCommitUid);
    if (head == null) throw StateError('Missing bank head: ${bank.headCommitUid}');
    if (!head.isFrozen) return head.uid;
    final draft = BankCommit(
      uid: CommitUid.generateUUID(),
      parentUid: head.uid,
      isFrozen: false,
    );
    await _bankRepository.insertCommit(tx, commit: draft, changes: const []);
    await _banks.setHead(tx, bank.id, draft.uid);
    return draft.uid;
  }

  Future<BankChange?> _findInDraft(
    sqlite.SqliteReadContext tx,
    CommitUid draft,
    BankEntityIdentity<Object?> identity,
  ) async {
    for (final change in await _changes.getByCommit(tx, draft)) {
      if (change.getEntityIdentity() == identity) return change;
    }
    return null;
  }
}
