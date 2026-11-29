import '../identity/entity_id.dart';
import 'bank_change.dart';
import 'bank_commit.dart';
import 'bank_entity_identity.dart';

/// Lightweight editorial snapshot. No change payloads are retained.
final class BankState {
  final CommitUid headCommitUid;
  final List<BankCommit> commits;
  final Map<BankEntityIdentity<Object?>, BankChangeRef> activeEntities;

  BankState._(this.headCommitUid, this.commits, this.activeEntities);

  /// Consumes commits from root to head, and changes in ascending change ID order.
  /// The loader may release each commit's payloads before reading the next one.
  static Future<BankState> build(
    Iterable<BankCommit> commits,
    Future<Iterable<BankChange>> Function(CommitUid) loadChanges,
  ) async {
    final history = List<BankCommit>.unmodifiable(commits);
    if (history.isEmpty) throw ArgumentError('A bank must contain a root commit');
    final active = <BankEntityIdentity<Object?>, BankChangeRef>{};
    final seen = <CommitUid>{};
    CommitUid? parent;
    for (final commit in history) {
      if (commit.parentUid != parent || !seen.add(commit.uid)) {
        throw ArgumentError('Commits must form a linear root-to-head ancestry');
      }
      final changes = await loadChanges(commit.uid);
      commit.validateChanges(changes);
      var previousId = -1;
      for (final change in changes) {
        if (change.ref.commitUid != commit.uid || change.ref.changeId <= previousId) {
          throw ArgumentError('Changes must belong to the commit and be ordered');
        }
        previousId = change.ref.changeId;
        final identity = change.getEntityIdentity();
        final current = active[identity];
        if (change.changeType.startsWith('add ')) {
          if (current != null || change.previousChangeRef != null) {
            throw ArgumentError('Addition requires an absent entity and no previous change');
          }
          if (identity is BankLanguagesIdentity && commit.parentUid != null) {
            throw ArgumentError('Bank languages can only be added in the root commit');
          }
          active[identity] = change.ref;
        } else {
          if (current == null || change.previousChangeRef != current) {
            throw ArgumentError('A change must reference the current entity definition');
          }
          if (change.changeType.startsWith('remove ')) {
            active.remove(identity);
          } else {
            active[identity] = change.ref;
          }
        }
      }
      parent = commit.uid;
    }
    return BankState._(history.last.uid, history, Map.unmodifiable(active));
  }
}
