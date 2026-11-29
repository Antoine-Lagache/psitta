import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/exercise/exercise.dart';

/// Provides reading and writing practice for a character or word.
class CharacterExercise extends Exercise {
  final int contentId;
  final ContentId? editorialContentId;

  CharacterExercise({
    required this.contentId,
    this.editorialContentId,
    super.editorialId,
    required super.id,
    required super.status,
    required super.srsState,
    super.trainingCountMax,
    super.trainingCount,
  });

  @override
  int getContentId() => contentId;
}
