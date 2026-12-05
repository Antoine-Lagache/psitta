import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';
import 'package:test/test.dart';

void main() {
  test('resolves typed numeric links against the selected head', () async {
    final root = CommitUid('root');
    final head = CommitUid('head');
    final commits = [
      BankCommit(uid: root, parentUid: null, isFrozen: true),
      BankCommit(uid: head, parentUid: root, isFrozen: true),
    ];
    BankChange change(CommitUid uid, int id, String type, Map<String, Object?> payload) =>
        BankChange(
          ref: BankChangeRef(commitUid: uid, changeId: id),
          previousChangeRef: null,
          changeType: type,
          payload: payload,
        );
    final rootChanges = [
      change(root, 0, 'add learning bank', {
        'source_language': 'en',
        'target_language': 'ja',
        'name': 'Test',
      }),
      change(root, 2, 'add exercise', {
        'exercise_id': 7,
        'exercise_type': 'word',
        'content_id': 7,
        'priority_order': 7,
        'training_count_max': 0,
      }),
      change(root, 3, 'add content', {'content_id': 7, 'fields': []}),
      change(root, 4, 'add sentence group', {'sentence_group_id': 7, 'sentence_ids': []}),
    ];
    final headChanges = [
      change(head, 1, 'add sentence', {'sentence_id': 7, 'content_id': 7}),
    ];
    final state = await BankState.build(
      commits,
      (uid) async => uid == root ? rootChanges : headChanges,
    );
    expect(BankReferenceMapper.exercise(state, 7), ExerciseId((root, 2)));
    expect(BankReferenceMapper.content(state, 7), ContentId((root, 3)));
    expect(BankReferenceMapper.sentenceGroup(state, 7), SentenceGroupId((root, 4)));
    expect(BankReferenceMapper.sentence(state, 7), SentenceId((head, 1)));
    expect(() => BankReferenceMapper.content(state, 8), throwsStateError);

    final earlier = await BankState.build([commits.first], (_) async => rootChanges);
    expect(BankReferenceMapper.content(earlier, 7), ContentId((root, 3)));
    expect(() => BankReferenceMapper.sentence(earlier, 7), throwsStateError);
  });
}
