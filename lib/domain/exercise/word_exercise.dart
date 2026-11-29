import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise.dart';

/// Represents a single-content flashcard governed directly by the SRS state.
class WordExercise extends Exercise {
  final int contentId;
  final ContentId? editorialContentId;

  WordExercise({
    required this.contentId,
    this.editorialContentId,
    super.editorialId,
    required super.id,
    required super.status,
    required super.srsState,
  });

  @override
  int getContentId() => contentId;
}
