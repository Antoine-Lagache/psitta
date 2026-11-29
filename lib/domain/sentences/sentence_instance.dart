import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/srs/sentence_state.dart';

/// Links one sentence content item to its independent learning state.
class SentenceInstance {
  /// Numeric payload identity used to track per-exercise sentence progression.
  final int id;

  /// Exact editorial definition used for answer history.
  /// Nullable only during the legacy persistence transition.
  final SentenceId? editorialId;
  final ContentId? editorialContentId;
  final int contentId;
  final SentenceState state;

  SentenceInstance({
    required this.id,
    required this.contentId,
    required this.state,
    this.editorialId,
    this.editorialContentId,
  });
}
