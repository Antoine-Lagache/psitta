import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise.dart';

/// Provides reading and writing practice for a character or word.
class CharacterExercise extends Exercise {
  final ContentId contentId;

  CharacterExercise({
    required this.contentId,
    required super.exerciseId,
    required super.id,
    required super.status,
    required super.srsState,
    super.trainingCountMax,
    super.trainingCount,
  });

  @override
  ContentId getContentId() => contentId;
}
