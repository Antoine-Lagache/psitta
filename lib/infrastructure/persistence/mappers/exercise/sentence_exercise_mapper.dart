import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise.dart';
import 'package:psitta/domain/exercise/sentence_exercise.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/srs_state_mapper.dart';
import 'package:psitta/infrastructure/persistence/models/exercise/exercise_persistence.dart';

export 'package:psitta/domain/exercise/sentence_exercise.dart';
export 'package:psitta/infrastructure/persistence/models/exercise/exercise_persistence.dart';

/// Translates sentence exercises and supplies their initial SRS state.
class SentenceExerciseMapper {
  const SentenceExerciseMapper();

  static SentenceExercise fromBankChange({
    required BankChange change,
    required BankState state,
    required ExerciseProgressId progressId,
    required SRSState srsState,
    required ExerciseStatus status,
    required SentenceGroup sentences,
  }) {
    final payload = change.payload;
    if (change.changeType != 'add exercise' || payload['exercise_type'] != 'sentence') {
      throw ArgumentError('Expected a sentence exercise definition');
    }
    final id = BankReferenceMapper.exercise(state, payload['exercise_id'] as int);
    if (id.value != change.ref.value || srsState.exerciseId != progressId) {
      throw ArgumentError('Exercise definition or progression does not match');
    }
    final groupId = payload['sentence_group_id'] as int;
    if (sentences.editorialId != BankReferenceMapper.sentenceGroup(state, groupId)) {
      throw ArgumentError('Sentence group does not match the exercise');
    }
    return SentenceExercise(
      id: progressId,
      editorialId: id,
      status: status,
      srsState: srsState,
      sentences: sentences,
      trainingCountMax: payload['training_count_max'] as int,
    );
  }

  static SentenceExercise sentenceToDomain(
    SentenceExercisePersistence persistence,
    bool hasHistory,
    SentenceGroup sentences,
  ) {
    return SentenceExercise(
      id: ExerciseProgressId(persistence.id!),
      status: hasHistory ? ExerciseStatus.toReview : ExerciseStatus.newExercise,
      srsState: SRSStateMapper.toDomainSrsState(
        persistence.srsState,
        exerciseId: persistence.id!,
      ),

      sentences: sentences,
      trainingCountMax: persistence.trainingCountMax,
    );
  }

  static SentenceExercisePersistence sentenceToPersistence(SentenceExercise domain) {
    return SentenceExercisePersistence(
      id: domain.id.value,
      srsState: SRSStateMapper.toPersistenceSrsState(domain.srsState),
      sentenceGroupId: domain.groupId,
      trainingCountMax: domain.trainingCountMax,
    );
  }

  static SentenceExercisePersistence newSentenceExercise(
    int sentenceGroupId,
    int trainingCountMax, {
    int? id,
  }) {
    return SentenceExercisePersistence(
      id: id,
      srsState: SRSStateMapper.toPersistenceSrsState(SRSState()),
      sentenceGroupId: sentenceGroupId,
      trainingCountMax: trainingCountMax,
    );
  }
}
