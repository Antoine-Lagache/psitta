import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/srs/sentence_state.dart';

/// Links one sentence content item to its independent learning state.
class SentenceInstance {
  /// Numeric payload identity used to track per-exercise sentence progression.
  final int entityId;

  /// Exact editorial definition used for answer history.
  final SentenceId id;
  final ContentId contentId;
  final SentenceState state;

  SentenceInstance({
    required this.id,
    required this.contentId,
    required this.state,
    required this.entityId,
  });
}
