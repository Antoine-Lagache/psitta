import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';
import 'package:psitta/domain/sentences/sentence_group.dart';
import 'package:psitta/domain/sentences/sentence_instance.dart';
import 'package:psitta/domain/srs/sentence_state.dart';
import 'package:psitta/infrastructure/persistence/models/sentence/sentence_group_persistence.dart';

/// Translates sentence-group aggregates and their learning state.
class SentenceMapper {
  const SentenceMapper();

  static SentenceInstance instanceFromBankChange({
    required BankChange change,
    required BankState state,
    required SentenceState progress,
  }) {
    if (change.changeType != 'add sentence') {
      throw ArgumentError('Expected a sentence definition');
    }
    final id = change.payload['sentence_id'] as int;
    final contentId = change.payload['content_id'] as int;
    final ref = BankReferenceMapper.sentence(state, id);
    if (ref.value != change.ref.value) {
      throw ArgumentError('Sentence definition is not active');
    }
    return SentenceInstance(
      id: ref,
      entityId: id,
      contentId: BankReferenceMapper.content(state, contentId),
      state: progress,
    );
  }

  static SentenceGroup groupFromBankChange({
    required BankChange change,
    required BankState state,
    required List<SentenceInstance> sentences,
  }) {
    if (change.changeType != 'add sentence group') {
      throw ArgumentError('Expected a sentence group definition');
    }
    final id = change.payload['sentence_group_id'] as int;
    final ref = BankReferenceMapper.sentenceGroup(state, id);
    final ids = change.payload['sentence_ids'] as List;
    if (ref.value != change.ref.value || ids.length != sentences.length) {
      throw ArgumentError('Sentence group definition does not match');
    }
    for (var i = 0; i < ids.length; i++) {
      if (sentences[i].id !=
          BankReferenceMapper.sentence(state, ids[i] as int)) {
        throw ArgumentError('Sentence group members do not match');
      }
    }
    return SentenceGroup(id: ref, sentences: sentences);
  }

  /// Builds a new sentence instance with its initial state.
  static SentenceInstancePersistence newInstance(int contentId) {
    return SentenceInstancePersistence(
      contentId: contentId,
      sentenceState: _toPersistenceSentenceState(SentenceState()),
    );
  }

  static SentenceStatePersistence _toPersistenceSentenceState(SentenceState domain) {
    return SentenceStatePersistence(
      shownCount: domain.shownCount,
      accumulatedScore: domain.accumulatedScore,
      isInLearning: domain.isInLearning,
    );
  }

}
