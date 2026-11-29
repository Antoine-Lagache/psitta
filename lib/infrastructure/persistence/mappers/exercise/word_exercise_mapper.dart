import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise_status.dart';
import 'package:psitta/domain/exercise/word_exercise.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/srs_state_mapper.dart';
import 'package:psitta/infrastructure/persistence/models/exercise/exercise_persistence.dart';

export 'package:psitta/domain/exercise/word_exercise.dart';
export 'package:psitta/infrastructure/persistence/models/exercise/exercise_persistence.dart';

/// Translates word exercises and supplies their initial SRS state.
class WordExerciseMapper {
  const WordExerciseMapper();

  static WordExercise fromBankChange({
    required BankChange change,
    required BankState state,
    required ExerciseProgressId progressId,
    required SRSState srsState,
    required ExerciseStatus status,
  }) {
    final payload = change.payload;
    if (change.changeType != 'add exercise' || payload['exercise_type'] != 'word') {
      throw ArgumentError('Expected a word exercise definition');
    }
    final id = BankReferenceMapper.exercise(state, payload['exercise_id'] as int);
    if (id.value != change.ref.value || srsState.exerciseId != progressId) {
      throw ArgumentError('Exercise definition or progression does not match');
    }
    final contentId = payload['content_id'] as int;
    return WordExercise(
      id: progressId,
      exerciseId: id,
      status: status,
      srsState: srsState,
      contentId: BankReferenceMapper.content(state, contentId),
    );
  }

  static WordExercisePersistence newWordExercise(int contentId, {int? id}) {
    return WordExercisePersistence(
      id: id,
      srsState: SRSStateMapper.toPersistenceSrsState(SRSState()),
      contentId: contentId,
    );
  }
}
