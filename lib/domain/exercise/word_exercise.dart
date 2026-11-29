import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise.dart';

/// Represents a single-content flashcard governed directly by the SRS state.
class WordExercise extends Exercise {
  final ContentId contentId;

  WordExercise({
    required this.contentId,
    required super.exerciseId,
    required super.id,
    required super.status,
    required super.srsState,
  });

  @override
  ContentId getContentId() => contentId;
}
