import 'package:psitta/utils/media_reference.dart';
import '../identity/entity_id.dart';
import 'bank_change.dart';
import 'bank_commit.dart';
import 'bank_entity_identity.dart';

/// Lightweight editorial snapshot. No change payloads are retained.
final class BankState {
  final CommitUid headCommitUid;
  final List<BankCommit> commits;
  final Map<BankEntityIdentity<Object?>, BankChangeRef> activeEntities;

  // Dependency index kept so that a child commit can be applied on top of
  // this state without replaying its ancestors.
  final Map<BankEntityIdentity<Object?>, List<BankEntityIdentity<Object?>>> _links;
  final Map<BankEntityIdentity<Object?>, int> _sentenceTraining;

  BankState._(
    this.headCommitUid,
    this.commits,
    this.activeEntities,
    this._links,
    this._sentenceTraining,
  );

  /// Consumes commits from root to head, and changes in ascending change ID order.
  /// The loader may release each commit's payloads before reading the next one.
  static Future<BankState> build(
    Iterable<BankCommit> commits,
    Future<Iterable<BankChange>> Function(CommitUid) loadChanges,
  ) async {
    final history = List<BankCommit>.unmodifiable(commits);
    if (history.isEmpty) throw ArgumentError('A bank must contain a root commit');
    return _apply(null, history, loadChanges);
  }

  /// Applies [children], from this head's child downwards, to this state.
  Future<BankState> extend(
    Iterable<BankCommit> children,
    Future<Iterable<BankChange>> Function(CommitUid) loadChanges,
  ) => _apply(this, List.unmodifiable(children), loadChanges);

  static Future<BankState> _apply(
    BankState? base,
    List<BankCommit> added,
    Future<Iterable<BankChange>> Function(CommitUid) loadChanges,
  ) async {
    final history = [...?base?.commits, ...added];
    final active = <BankEntityIdentity<Object?>, BankChangeRef>{...?base?.activeEntities};
    final links = <BankEntityIdentity<Object?>, List<BankEntityIdentity<Object?>>>{
      ...?base?._links,
    };
    final sentenceTraining = <BankEntityIdentity<Object?>, int>{
      ...?base?._sentenceTraining,
    };
    final seen = <CommitUid>{...?base?.commits.map((commit) => commit.uid)};
    CommitUid? parent = base?.headCommitUid;
    var parentFrozen = base?.commits.last.isFrozen ?? true;
    for (final commit in added) {
      if (commit.parentUid != parent || !seen.add(commit.uid)) {
        throw ArgumentError('Commits must form a linear root-to-head ancestry');
      }
      if (!parentFrozen) {
        throw ArgumentError('Every ancestor commit must be frozen');
      }
      if (commit.formatVersion != 1) {
        throw ArgumentError('Unsupported bank format: ${commit.formatVersion}');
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
            throw ArgumentError(
              'Addition requires an absent entity and no previous change',
            );
          }
          if (identity is LearningBankIdentity) {
            if (parent != null || active.isNotEmpty) {
              throw ArgumentError('Bank metadata must be the first root change');
            }
          } else if (!active.containsKey(const LearningBankIdentity())) {
            throw ArgumentError('Bank metadata must precede all other changes');
          }
          active[identity] = change.ref;
          links[identity] = _references(change);
          if (change.changeType == 'add exercise' &&
              change.payload['exercise_type'] == 'sentence') {
            sentenceTraining[identity] = change.payload['training_count_max'] as int;
          }
        } else {
          if (current == null || change.previousChangeRef != current) {
            throw ArgumentError('A change must reference the current entity definition');
          }
          if (change.changeType.startsWith('remove ')) {
            active.remove(identity);
            links.remove(identity);
            sentenceTraining.remove(identity);
          } else {
            active[identity] = change.ref;
            links[identity] = _references(change);
          }
        }
      }
      if (!active.containsKey(const LearningBankIdentity())) {
        throw ArgumentError('The root commit must define bank metadata');
      }
      // References are resolved at the end of each commit, so definitions
      // may refer to another entity added later in the same commit.
      for (final entry in links.entries) {
        for (final target in entry.value) {
          if (!active.containsKey(target)) {
            throw ArgumentError(
              'Missing reference ${target.runtimeType}: ${target.value} in ${entry.key.runtimeType}: ${entry.key.value}',
            );
          }
        }
      }
      for (final entry in sentenceTraining.entries) {
        final group = links[entry.key]!.single;
        final memberCount = links[group]!.length;
        if (memberCount == 0 || entry.value > memberCount) {
          throw ArgumentError('Sentence exercise training exceeds its group size');
        }
      }
      parent = commit.uid;
      parentFrozen = commit.isFrozen;
    }
    return BankState._(
      history.last.uid,
      List.unmodifiable(history),
      Map.unmodifiable(active),
      links,
      sentenceTraining,
    );
  }

  static List<BankEntityIdentity<Object?>> _references(BankChange change) {
    final payload = change.payload;
    return switch (change.changeType) {
      'add exercise' => [
        if (payload['exercise_type'] == 'sentence')
          SentenceGroupIdentity(payload['sentence_group_id'] as int)
        else
          ContentIdentity(payload['content_id'] as int),
      ],
      'add sentence' => [ContentIdentity(payload['content_id'] as int)],
      'add sentence group' => [
        for (final id in payload['sentence_ids'] as List) SentenceIdentity(id as int),
      ],
      'add content' => [
        for (final field in (payload['fields'] as List).cast<Map<String, Object?>>()) ...[
          if (field['media_sha256'] case final String sha) MediaIdentity(sha),
          if (field['value_type'] == 'html')
            for (final hash in mediaHashesInHtml(field['text_value'] as String))
              MediaIdentity(hash),
        ],
      ],
      'add session profile list' || 'update session profile list' => [
        for (final id in payload['profile_ids'] as List)
          SessionProfileIdentity(id as String),
      ],
      _ => [],
    };
  }
}
