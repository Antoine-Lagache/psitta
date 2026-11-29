import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_sentence_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/bank_exercise_mapper.dart';
import 'package:test/test.dart';

void main() {
  test('reconstructs exercise and sentence definitions across commits', () async {
    final root = CommitUid('root');
    final head = CommitUid('head');
    BankChange change(CommitUid uid, int id, String type, Map<String, Object?> payload) =>
        BankChange(
          ref: BankChangeRef(commitUid: uid, changeId: id),
          previousChangeRef: null,
          changeType: type,
          payload: payload,
        );
    final metadata = change(root, 0, 'add learning bank', {
      'source_language': 'en',
      'target_language': 'ja',
      'name': 'Test',
    });
    final content = change(root, 1, 'add content', {'content_id': 7});
    final first = change(root, 2, 'add sentence', {'sentence_id': 8, 'content_id': 7});
    final second = change(head, 0, 'add sentence', {'sentence_id': 9, 'content_id': 7});
    final group = change(head, 1, 'add sentence group', {
      'sentence_group_id': 3,
      'sentence_ids': [9, 8],
    });
    final exercise = change(head, 2, 'add exercise', {
      'exercise_id': 4,
      'exercise_type': 'sentence',
      'sentence_group_id': 3,
      'priority_order': 10,
      'training_count_max': 2,
    });
    final word = change(head, 3, 'add exercise', {
      'exercise_id': 5,
      'exercise_type': 'word',
      'content_id': 7,
      'priority_order': 11,
      'training_count_max': 0,
    });
    final state = await BankState.build([
      BankCommit(uid: root, parentUid: null, isFrozen: true),
      BankCommit(uid: head, parentUid: root, isFrozen: true),
    ], (uid) async {
      return uid == root ? [metadata, content, first] : [second, group, exercise, word];
    });
    final definition = BankExerciseMapper.fromChange(exercise, state);
    expect(definition.id, ExerciseId((head, 2)));
    expect(definition.trainingCountMax, 2);
    expect(definition.sentenceGroupId, SentenceGroupId((head, 1)));
    expect(definition.contentId, isNull);
    expect(BankExerciseMapper.fromChange(word, state).contentId, ContentId((root, 1)));
    expect(BankSentenceMapper.groupFromChange(group, state).sentenceIds, [
      SentenceId((head, 0)),
      SentenceId((root, 2)),
    ]);
    final sentence = BankSentenceMapper.sentenceFromChange(first, state);
    expect(sentence.entityId, 8);
    expect(sentence.id, SentenceId((root, 2)));
    expect(sentence.contentId, ContentId((root, 1)));
    expect(() => BankExerciseMapper.fromChange(content, state), throwsArgumentError);
  });
}
