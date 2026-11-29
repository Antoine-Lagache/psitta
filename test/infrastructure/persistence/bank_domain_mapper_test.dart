import 'package:psitta/domain/history/exercise_history_entry.dart';
import 'package:psitta/application/models/content/field_value.dart';
import 'package:psitta/application/models/content/media.dart';
import 'package:psitta/domain/exercise/exercise.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/domain/sessions/session_result.dart';
import 'package:psitta/domain/sessions/session_type.dart';
import 'package:psitta/domain/srs/sentence_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/content_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/character_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/sentence_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/word_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise_history_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/sentence_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/session/session_result_mapper.dart';
import 'package:test/test.dart';

void main() {
  final root = CommitUid('root');
  final head = CommitUid('head');
  final progressId = ExerciseProgressId(42);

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
  final content = change(root, 1, 'add content', {
    'content_id': 7,
    'fields': [
      {'value_type': 'text', 'side': 'front', 'display_order': 0, 'text_value': 'Hello'},
      {'value_type': 'audio', 'side': 'back', 'display_order': 1, 'media_sha256': 'a'},
    ],
  });
  final first = change(root, 2, 'add sentence', {'sentence_id': 8, 'content_id': 7});
  final mediaChange = change(root, 3, 'add media', {
    'sha256': 'a',
    'filename': 'audio.ogg',
    'mime_type': 'audio/ogg',
    'size': 5,
  });
  final second = change(head, 0, 'add sentence', {'sentence_id': 9, 'content_id': 7});
  final group = change(head, 1, 'add sentence group', {
    'sentence_group_id': 3,
    'sentence_ids': [9, 8],
  });
  final sentence = change(head, 2, 'add exercise', {
    'exercise_id': 4,
    'exercise_type': 'sentence',
    'priority_order': 4,
    'sentence_group_id': 3,
    'training_count_max': 2,
  });
  final word = change(head, 3, 'add exercise', {
    'exercise_id': 5,
    'exercise_type': 'word',
    'priority_order': 5,
    'training_count_max': 0,
    'content_id': 7,
  });
  final character = change(head, 4, 'add exercise', {
    'exercise_id': 6,
    'exercise_type': 'character',
    'priority_order': 6,
    'content_id': 7,
    'training_count_max': 1,
  });
  late BankState state;

  setUp(() async {
    state = await BankState.build(
      [
        BankCommit(uid: root, parentUid: null, isFrozen: true),
        BankCommit(uid: head, parentUid: root, isFrozen: true),
      ],
      (uid) async {
        return uid == root
            ? [metadata, content, first, mediaChange]
            : [second, group, sentence, word, character];
      },
    );
  });

  test('word and character exercises resolve inherited content and local state', () {
    final srs = SRSState(exerciseId: progressId);
    final w = WordExerciseMapper.fromBankChange(
      change: word,
      state: state,
      progressId: progressId,
      srsState: srs,
      status: ExerciseStatus.toReview,
    );
    expect(w.id, progressId);
    expect(w.exerciseId, ExerciseId((head, 3)));
    expect(w.contentId, ContentId((root, 1)));
    expect(w.srsState, same(srs));
    final c = CharacterExerciseMapper.fromBankChange(
      change: character,
      state: state,
      progressId: progressId,
      srsState: srs,
      status: ExerciseStatus.newExercise,
    );
    expect(c.exerciseId, ExerciseId((head, 4)));
    expect(c.contentId, ContentId((root, 1)));
    expect(c.trainingCountMax, 1);
    expect(
      () => WordExerciseMapper.fromBankChange(
        change: word,
        state: state,
        progressId: progressId,
        srsState: SRSState(exerciseId: ExerciseProgressId(43)),
        status: ExerciseStatus.newExercise,
      ),
      throwsArgumentError,
    );
  });

  test('sentence group preserves order, exact identities and learner states', () {
    final progress = SentenceState(shownCount: 3);
    final a = SentenceMapper.instanceFromBankChange(
      change: first,
      state: state,
      progress: progress,
    );
    final b = SentenceMapper.instanceFromBankChange(
      change: second,
      state: state,
      progress: SentenceState(),
    );
    final g = SentenceMapper.groupFromBankChange(
      change: group,
      state: state,
      sentences: [b, a],
    );
    expect(g.id, SentenceGroupId((head, 1)));
    expect(a.entityId, 8);
    expect(a.id, SentenceId((root, 2)));
    expect(a.contentId, ContentId((root, 1)));
    expect(a.state, same(progress));
    final exercise = SentenceExerciseMapper.fromBankChange(
      change: sentence,
      state: state,
      progressId: progressId,
      srsState: SRSState(exerciseId: progressId),
      status: ExerciseStatus.newExercise,
      sentences: g,
    );
    expect(exercise.exerciseId, ExerciseId((head, 2)));
    expect(exercise.trainingCountMax, 2);
    expect(exercise.sentences.sentences, [b, a]);
    expect(
      () => SentenceMapper.groupFromBankChange(
        change: group,
        state: state,
        sentences: [a, b],
      ),
      throwsArgumentError,
    );
    exercise.recordAnswer(
      SubmittedExerciseAnswer(grade: Grade.good, answeredAt: DateTime.utc(2026)),
      ExerciseStatus.newExercise,
    );
    expect(exercise.newHistoryEntry.single.sentenceId, SentenceId((head, 0)));
  });

  test('content reconstructs text and media fields without legacy IDs', () {
    final media = Media(
      id: 1,
      path: 'audio.ogg',
      mimeType: 'audio/ogg',
      size: 5,
      sha256: 'a',
    );
    final result = ContentMapper.fromBankChange(
      change: content,
      state: state,
      mediaBySha: {'a': media},
    );
    expect(result.id, ContentId((root, 1)));
    expect((result.fields.first.value as TextFieldValue).value, 'Hello');
    expect((result.fields.last.value as MediaFieldValue).media, same(media));
    expect(result.fields.map((field) => field.displayOrder), [0, 1]);
    expect(
      () => ContentMapper.fromBankChange(change: content, state: state, mediaBySha: {}),
      throwsStateError,
    );
  });

  test('history round trip preserves exact sentence reference', () {
    final entry = ExerciseHistoryEntry(
      id: ExerciseHistoryId(1),
      exerciseId: progressId,
      sentenceId: SentenceId((root, 2)),
      grade: Grade.good,
      answeredAt: DateTime.utc(2026),
      status: ExerciseStatus.learning,
    );
    final row = ExerciseHistoryMapper.toPersistence(entry);
    final restored = ExerciseHistoryMapper.toDomain(row);
    expect(ExerciseHistoryMapper.toPersistence(restored), row);
    expect(restored.sentenceId, entry.sentenceId);
    expect(
      () => ExerciseHistoryMapper.toDomain({...row, 'sentence_change_id': null}),
      throwsStateError,
    );
  });

  test('session mapping preserves immutable bank context and counts', () {
    final bank = LearningBankId(1);
    final result = SessionResult(
      sessionType: SessionType.wordSession,
      bankId: bank,
      commitUid: head,
    )..numberOfUniqueExercisesCompleted = 4;
    final mapped = SessionResultMapper.toDomain(
      SessionResultMapper.toPersistence(result),
      bankId: bank,
      commitUid: head,
    );
    expect(mapped.bankId, bank);
    expect(mapped.commitUid, head);
    expect(mapped.numberOfUniqueExercisesCompleted, 4);
  });
}
