import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise_status.dart';
import 'package:psitta/domain/exercise/character_exercise.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/srs_state_mapper.dart';
import 'package:psitta/infrastructure/persistence/models/exercise/exercise_persistence.dart';

/// Translates character exercises and initializes their FSRS and training state.
class CharacterExerciseMapper {
  const CharacterExerciseMapper();

  static CharacterExercise fromBankChange({
    required BankChange change,
    required BankState state,
    required ExerciseProgressId progressId,
    required SRSState srsState,
    required ExerciseStatus status,
  }) {
    final payload = change.payload;
    if (change.changeType != 'add exercise' || payload['exercise_type'] != 'character') {
      throw ArgumentError('Expected a character exercise definition');
    }
    final id = BankReferenceMapper.exercise(state, payload['exercise_id'] as int);
    if (id.value != change.ref.value || srsState.exerciseId != progressId) {
      throw ArgumentError('Exercise definition or progression does not match');
    }
    final contentId = payload['content_id'] as int;
    return CharacterExercise(
      id: progressId,
      editorialId: id,
      status: status,
      srsState: srsState,
      contentId: contentId,
      editorialContentId: BankReferenceMapper.content(state, contentId),
      trainingCountMax: payload['training_count_max'] as int,
    );
  }

  static CharacterExercise characterToDomain(
    CharacterExercisePersistence persistence,
    bool hasHistory,
  ) {
    return CharacterExercise(
      id: ExerciseProgressId(persistence.id!),
      status: hasHistory ? ExerciseStatus.toReview : ExerciseStatus.newExercise,
      srsState: SRSStateMapper.toDomainSrsState(
        persistence.srsState,
        exerciseId: persistence.id!,
      ),
      contentId: persistence.contentId,
      trainingCountMax: persistence.trainingCountMax,
    );
  }

  static CharacterExercisePersistence characterToPersistence(CharacterExercise domain) {
    return CharacterExercisePersistence(
      id: domain.id.value,
      srsState: SRSStateMapper.toPersistenceSrsState(domain.srsState),
      trainingCountMax: domain.trainingCountMax,
      contentId: domain.contentId,
    );
  }

  static CharacterExercisePersistence newCharacterExercise(
    int contentId, {
    int trainingCountMax = 0,
    int? id,
  }) {
    return CharacterExercisePersistence(
      id: id,
      srsState: SRSStateMapper.toPersistenceSrsState(SRSState()),
      trainingCountMax: trainingCountMax,
      contentId: contentId,
    );
  }
}
