import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';

typedef BankSentenceDefinition = ({
  SentenceId id,
  int entityId,
  ContentId contentId,
});

typedef BankSentenceGroupDefinition = ({
  SentenceGroupId id,
  List<SentenceId> sentenceIds,
});

/// Resolves editorial sentence links without loading learner state.
final class BankSentenceMapper {
  const BankSentenceMapper();

  static BankSentenceDefinition sentenceFromChange(BankChange change, BankState state) {
    if (change.changeType != 'add sentence') {
      throw ArgumentError('Expected a sentence definition');
    }
    final payload = change.payload;
    final entityId = payload['sentence_id'] as int;
    final id = BankReferenceMapper.sentence(state, entityId);
    if (id.value != change.ref.value) {
      throw ArgumentError('Sentence definition is not active in the selected state');
    }
    return (
      id: id,
      entityId: entityId,
      contentId: BankReferenceMapper.content(state, payload['content_id'] as int),
    );
  }

  static BankSentenceGroupDefinition groupFromChange(
    BankChange change,
    BankState state,
  ) {
    if (change.changeType != 'add sentence group') {
      throw ArgumentError('Expected a sentence group definition');
    }
    final payload = change.payload;
    final id = BankReferenceMapper.sentenceGroup(
      state,
      payload['sentence_group_id'] as int,
    );
    if (id.value != change.ref.value) {
      throw ArgumentError('Group definition is not active in the selected state');
    }
    final ids = payload['sentence_ids'] as List;
    return (
      id: id,
      sentenceIds: List<SentenceId>.unmodifiable(
        ids.map((id) => BankReferenceMapper.sentence(state, id as int)),
      ),
    );
  }
}
