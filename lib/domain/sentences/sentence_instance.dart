import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/srs/sentence_state.dart';

/// Links one sentence content item to its independent learning state.
class SentenceInstance {
  final int id;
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
