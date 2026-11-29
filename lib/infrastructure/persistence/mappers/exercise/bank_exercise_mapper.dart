import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';

/// Editorial exercise data, independent of local learner progression.
typedef BankExerciseDefinition = ({
  ExerciseId id,
  String type,
  int priorityOrder,
  int trainingCountMax,
  ContentId? contentId,
  SentenceGroupId? sentenceGroupId,
});

final class BankExerciseMapper {
  const BankExerciseMapper();

  static BankExerciseDefinition fromChange(BankChange change, BankState state) {
    if (change.changeType != 'add exercise') {
      throw ArgumentError('Expected an exercise definition');
    }
    final payload = change.payload;
    final id = BankReferenceMapper.exercise(state, payload['exercise_id'] as int);
    if (id.value != change.ref.value) {
      throw ArgumentError('Exercise definition is not active in the selected state');
    }
    final type = payload['exercise_type'];
    final priority = payload['priority_order'];
    final training = payload['training_count_max'];
    if (priority is! int || training is! int || training < 0) {
      throw ArgumentError('Invalid exercise priority or training count');
    }
    switch (type) {
      case 'word':
      case 'character':
        return (
          id: id,
          type: type as String,
          priorityOrder: priority,
          trainingCountMax: training,
          contentId: BankReferenceMapper.content(state, payload['content_id'] as int),
          sentenceGroupId: null,
        );
      case 'sentence':
        return (
          id: id,
          type: 'sentence',
          priorityOrder: priority,
          trainingCountMax: training,
          contentId: null,
          sentenceGroupId: BankReferenceMapper.sentenceGroup(
            state,
            payload['sentence_group_id'] as int,
          ),
        );
      default:
        throw ArgumentError('Unsupported exercise type: $type');
    }
  }
}
