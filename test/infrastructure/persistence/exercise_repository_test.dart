import 'package:psitta/domain/answer/exercise_answer.dart';
import 'package:psitta/domain/exercise/sentence_exercise.dart';
import 'package:psitta/domain/exercise/character_exercise.dart';
import 'package:psitta/domain/history/exercise_history_entry.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/sessions/session.dart';
import 'package:psitta/domain/srs/srs_config.dart';
import 'package:psitta/domain/srs/srs_state.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:psitta/infrastructure/persistence/repositories/exercise_history_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/session_repository.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;
import 'package:test/test.dart';

import 'package:psitta/domain/exercise/word_exercise.dart';
import 'package:psitta/infrastructure/persistence/repositories/exercise_repository.dart';

import 'support/persistence_test_database.dart';
import 'support/bank_fixture.dart';
import '../../support/srs_state_fixtures.dart';

void main() {
  late PersistenceTestDatabase testDatabase;
  late BankFixture bank;
  late sqlite.SqliteDatabase database;
  late ExerciseRepository repository;

  setUp(() async {
    testDatabase = await PersistenceTestDatabase.createTarget();
    database = testDatabase.database;
    bank = BankFixture(database);
    await bank.initialize();
    repository = ExerciseRepository(database);
  });

  tearDown(() => testDatabase.dispose());

  group('ExerciseRepository', () {
    test('enables foreign-key enforcement', () async {
      final foreignKeysEnabled = await database.writeTransaction((transaction) async {
        final result = await transaction.getAll('PRAGMA foreign_keys');
        return result.single['foreign_keys'];
      });

      expect(foreignKeysEnabled, 1);
    });

    test('reconstructs a word exercise from its progression', () async {
      final exerciseId = await bank.addExercise('word');

      expect(exerciseId.value, greaterThan(0));

      final exercise = await repository.getById(exerciseId);

      expect(exercise, isA<WordExercise>());
      final wordExercise = exercise as WordExercise;
      expect(wordExercise.id, exerciseId);
      expect(wordExercise.contentId.commitUid, bank.root);
      expect(wordExercise.status, ExerciseStatus.newExercise);
      expect(wordExercise.trainingCountMax, 0);
      expect(wordExercise.trainingCount, 0);
      expect(wordExercise.srsState.learningStepIndex, 0);
      expect(wordExercise.srsState.lastReview, isNull);
    });

    test('reconstructs sentence and character exercises', () async {
      final sentenceId = await bank.addExercise('sentence', trainingCountMax: 1);
      final sentence = await repository.getById(sentenceId) as SentenceExercise;
      expect(sentence.id, sentenceId);
      expect(sentence.trainingCount, 1);
      expect(sentence.trainingCountMax, 1);
      expect(sentence.sentences.sentences.single.state.shownCount, 0);
      final characterId = await bank.addExercise('character', trainingCountMax: 1);
      final character = await repository.getById(characterId) as CharacterExercise;
      expect(character.id, characterId);
      expect(character.trainingCount, 1);
      expect(character.trainingCountMax, 1);
      expect(character.status, ExerciseStatus.newExercise);
    });

    test('unknown progression returns null', () async {
      expect(await repository.getById(ExerciseProgressId(999)), isNull);
    });

    test('training history alone does not schedule a new exercise', () async {
      final id = await bank.addExercise('word');
      final exercise = (await repository.getById(id))!;
      exercise.newHistoryEntry.add(
        ExerciseHistoryEntry(
          exerciseId: id,
          grade: Grade.good,
          answeredAt: DateTime.utc(2026, 9, 18),
          status: ExerciseStatus.consolidating,
        ),
      );
      await repository.save(exercise);
      final exercises = await repository.getNewExercises(bank.bankId, 10, 'word');
      expect(exercises.single.id, id);
      expect(exercises.single.status, ExerciseStatus.newExercise);
      expect((await repository.getById(id))!.status, ExerciseStatus.newExercise);
      expect(await repository.countNewExercises(bank.bankId, 'word'), 1);
      expect(
        await repository.countDueExercises(
          bank.bankId,
          DateTime.utc(2026, 9, 18),
          'word',
        ),
        0,
      );
    });

    test('getDueExercises returns due exercises', () async {
      final id = await bank.addExercise('word');
      final exercise = (await repository.getById(id))!;
      final now = DateTime.utc(2026, 9, 18);
      exercise.srsState = reviewSrsState(
        exerciseId: id.value,
        lastReview: now.subtract(const Duration(days: 2)),
        interval: const Duration(days: 1),
      );
      await repository.save(exercise);
      expect(
        (await repository.getDueExercises(bank.bankId, now, 10, 'word')).single.id,
        id,
      );
    });

    test('session selection shares one snapshot for due and new exercises', () async {
      final fresh = await bank.addExercise('word');
      final due = await bank.addExercise('word');
      await bank.addExercise('character');
      final exercise = (await repository.getById(due))!;
      final now = DateTime.utc(2026, 9, 18);
      exercise.srsState = reviewSrsState(
        exerciseId: due.value,
        lastReview: now.subtract(const Duration(days: 2)),
        interval: const Duration(days: 1),
      );
      await repository.save(exercise);
      final selection = await repository.selectForSession(
        bank.bankId,
        now,
        reviewCount: 1,
        newCount: 1,
        type: 'word',
      );
      expect(selection.commitUid, bank.root);
      expect(selection.exercises.map((exercise) => exercise.id), [due, fresh]);
    });

    test('countNewExercises counts exercises with no FSRS review by type', () async {
      final wordExerciseId = await bank.addExercise('word');
      await bank.addExercise('sentence', trainingCountMax: 1);

      final reviewedWord = await repository.getById(wordExerciseId) as WordExercise;
      reviewedWord.srsState = reviewSrsState(
        exerciseId: wordExerciseId.value,
        lastReview: DateTime.utc(2026, 9, 18),
        interval: const Duration(days: 1),
      );
      reviewedWord.newHistoryEntry.add(
        ExerciseHistoryEntry(
          exerciseId: wordExerciseId,
          grade: Grade.good,
          answeredAt: DateTime.utc(2026, 9, 18),
          status: ExerciseStatus.newExercise,
        ),
      );
      await repository.save(reviewedWord);

      expect(await repository.countNewExercises(bank.bankId, 'word'), 0);
      expect(await repository.countNewExercises(bank.bankId, 'sentence'), 1);
      expect(await repository.countNewExercises(bank.bankId, null), 1);
    });

    test('countProgressByType classifies each exercise type independently', () async {
      await bank.addExercise('word');
      final wordStartedId = await bank.addExercise('word');
      final sentenceId = await bank.addExercise('sentence', trainingCountMax: 1);
      await bank.addExercise('character');
      final characterStartedId = await bank.addExercise('character');

      await database.execute(
        'UPDATE srs_state SET last_review = 100, stability = 30 WHERE exercise_progress_id = ?',
        [wordStartedId.value],
      );
      await database.execute(
        'UPDATE srs_state SET last_review = 100, stability = 31 WHERE exercise_progress_id = ?',
        [sentenceId.value],
      );
      await database.execute(
        'UPDATE srs_state SET last_review = 100, stability = NULL WHERE exercise_progress_id = ?',
        [characterStartedId.value],
      );

      expect(await repository.countProgressByType(bank.bankId), {
        'word': (notStarted: 1, started: 1, mastered: 0),
        'sentence': (notStarted: 0, started: 0, mastered: 1),
        'character': (notStarted: 1, started: 1, mastered: 0),
      });
    });

    test('countDueExercises filters by type and includes the exact boundary', () async {
      final now = DateTime.utc(2026, 9, 18, 12);
      final dueWordId = await bank.addExercise('word');
      final futureWordId = await bank.addExercise('word');

      final dueSentenceId = await bank.addExercise('sentence', trainingCountMax: 1);

      await database.execute(
        '''
        UPDATE srs_state
        SET due = CASE exercise_progress_id
          WHEN ? THEN ?
          WHEN ? THEN ?
          WHEN ? THEN ?
        END,
        last_review = ?
        WHERE exercise_progress_id IN (?, ?, ?)
        ''',
        [
          dueWordId.value,
          now.microsecondsSinceEpoch,
          futureWordId.value,
          now.add(const Duration(microseconds: 1)).microsecondsSinceEpoch,
          dueSentenceId.value,
          now.subtract(const Duration(days: 1)).microsecondsSinceEpoch,
          now.subtract(const Duration(days: 2)).microsecondsSinceEpoch,
          dueWordId.value,
          futureWordId.value,
          dueSentenceId.value,
        ],
      );

      expect(await repository.countDueExercises(bank.bankId, now, 'word'), 1);
      expect(await repository.countDueExercises(bank.bankId, now, 'sentence'), 1);
      expect(await repository.countDueExercises(bank.bankId, now, null), 2);
    });

    test('save round-trips every FSRS card field', () async {
      final exerciseId = await bank.addExercise('word');
      final exercise = await repository.getById(exerciseId);
      final reviewedAt = DateTime.utc(2026, 9, 4, 12, 30, 15, 250);

      final wordExercise = exercise as WordExercise;
      wordExercise.srsState = SRSState(
        exerciseId: exerciseId,
        state: fsrs.State.review,
        stability: 12.5,
        difficulty: 5.25,
        due: reviewedAt.add(const Duration(days: 7, minutes: 3)),
        lastReview: reviewedAt,
      );
      await repository.save(wordExercise);

      final savedExercise = await repository.getById(exerciseId);

      expect(savedExercise, isNotNull);
      expect(savedExercise!.id, exerciseId);
      expect(savedExercise.status, ExerciseStatus.toReview);
      expect(savedExercise.srsState.state, fsrs.State.review);
      expect(savedExercise.srsState.step, isNull);
      expect(savedExercise.srsState.stability, 12.5);
      expect(savedExercise.srsState.difficulty, 5.25);
      expect(savedExercise.srsState.interval, const Duration(days: 7, minutes: 3));
      expect(
        savedExercise.srsState.due,
        reviewedAt.add(const Duration(days: 7, minutes: 3)),
      );
      expect(savedExercise.srsState.lastReview?.toUtc(), reviewedAt);
      expect(savedExercise.srsState.learningStepIndex, -1);
    });

    test('answer persistence rolls back when the session update fails', () async {
      final exerciseId = await bank.addExercise('word');
      final exercise = (await repository.getById(exerciseId))!;
      final sessionRepository = SessionRepository(
        database,
        exerciseRepository: repository,
      );
      final session = Session(
        exercises: [exercise],
        sessionType: SessionType.wordSession,
        config: SRSConfig(),
        bankId: bank.bankId,
        commitUid: bank.root,
      );
      final answeredAt = DateTime(2026, 9, 4, 12);

      session.beginSession(answeredAt);
      final persistedSessionId = await sessionRepository.save(session);
      session.intermediateResult.id = persistedSessionId;
      final answeredExercise = session.currentExercise;
      session.submitAnswer(
        SubmittedExerciseAnswer(grade: Grade.again, answeredAt: answeredAt),
      );

      // Use a valid typed ID that does not identify a persisted session.
      session.intermediateResult.id = SessionResultId(persistedSessionId.value + 1);
      await expectLater(
        sessionRepository.saveAnswerProgress(session, answeredExercise),
        throwsA(anything),
      );

      final persistedExercise = await repository.getById(exerciseId);
      expect(persistedExercise!.srsState.lastReview, isNull);
      expect(answeredExercise.newHistoryEntry, hasLength(1));
      expect(
        await ExerciseHistoryRepository(database).getList(exerciseId: exerciseId),
        isEmpty,
      );

      final activeSnapshots = await database.readTransaction(
        (transaction) => transaction.getAll(
          'SELECT status_index FROM active_session_exercise WHERE session_result_id = ?',
          [persistedSessionId.value],
        ),
      );
      expect(activeSnapshots, hasLength(1));
      expect(activeSnapshots.single['status_index'], ExerciseStatus.newExercise.code);
    });

    test('resetProgress removes history and restores initial word state', () async {
      final exerciseId = await bank.addExercise('word');

      final exercise = await repository.getById(exerciseId);
      final wordExercise = exercise as WordExercise;

      wordExercise.newHistoryEntry.add(
        ExerciseHistoryEntry(
          exerciseId: exerciseId,
          grade: Grade.good,
          answeredAt: DateTime.utc(2026, 9, 4, 12),
          status: ExerciseStatus.newExercise,
        ),
      );
      wordExercise.srsState = reviewSrsState(
        exerciseId: exerciseId.value,
        interval: const Duration(days: 12),
        lastReview: DateTime.utc(2026, 9, 4, 12),
        stability: 15,
        difficulty: 6,
      );
      await repository.save(wordExercise);

      await repository.resetProgress(exerciseId);

      final resetExercise = await repository.getById(exerciseId);

      expect(resetExercise, isNotNull);
      expect(resetExercise!.id, exerciseId);
      expect(resetExercise.status, ExerciseStatus.newExercise);
      expect(resetExercise.srsState.state, fsrs.State.learning);
      expect(resetExercise.srsState.interval, Duration.zero);
      expect(resetExercise.srsState.stability, isNull);
      expect(resetExercise.srsState.difficulty, isNull);
      expect(resetExercise.srsState.lastReview, isNull);
      expect(resetExercise.srsState.learningStepIndex, 0);
      expect(
        await ExerciseHistoryRepository(database).getList(exerciseId: exerciseId),
        isEmpty,
      );
    });

    test('save and reset round-trip sentence progress', () async {
      final exerciseId = await bank.addExercise('sentence', trainingCountMax: 1);
      final exercise = await repository.getById(exerciseId) as SentenceExercise;
      final sentence = exercise.sentences.sentences.single;
      final reviewedAt = DateTime.utc(2026, 9, 4, 14);

      sentence.state.shownCount = 4;
      sentence.state.accumulatedScore = 2.7;
      sentence.state.isInLearning = true;
      exercise.srsState = reviewSrsState(
        exerciseId: exerciseId.value,
        interval: const Duration(days: 3),
        lastReview: reviewedAt,
      );
      exercise.newHistoryEntry.add(
        ExerciseHistoryEntry(
          exerciseId: exerciseId,
          grade: Grade.hard,
          answeredAt: reviewedAt,
          status: ExerciseStatus.newExercise,
          sentenceId: sentence.id,
        ),
      );

      await repository.save(exercise);

      final persisted = await repository.getById(exerciseId) as SentenceExercise;
      final persistedSentence = persisted.sentences.sentences.single;
      expect(exercise.newHistoryEntry, isEmpty);
      expect(persisted.status, ExerciseStatus.toReview);
      expect(persisted.srsState.lastReview?.toUtc(), reviewedAt);
      expect(persistedSentence.state.shownCount, 4);
      expect(persistedSentence.state.accumulatedScore, 2.7);
      expect(persistedSentence.state.isInLearning, isTrue);

      await repository.resetProgress(exerciseId);

      final reset = await repository.getById(exerciseId) as SentenceExercise;
      final resetSentence = reset.sentences.sentences.single;
      expect(reset.status, ExerciseStatus.newExercise);
      expect(reset.srsState.lastReview, isNull);
      expect(reset.srsState.learningStepIndex, 0);
      expect(resetSentence.state.shownCount, 0);
      expect(resetSentence.state.accumulatedScore, 0.0);
      expect(resetSentence.state.isInLearning, isFalse);
      expect(
        await ExerciseHistoryRepository(database).getList(exerciseId: exerciseId),
        isEmpty,
      );
    });
  });
}
