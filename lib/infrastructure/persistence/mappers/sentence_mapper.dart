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
      id: id,
      editorialId: ref,
      contentId: contentId,
      editorialContentId: BankReferenceMapper.content(state, contentId),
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
      if (sentences[i].editorialId !=
          BankReferenceMapper.sentence(state, ids[i] as int)) {
        throw ArgumentError('Sentence group members do not match');
      }
    }
    return SentenceGroup(id: id, editorialId: ref, sentences: sentences);
  }

  static SentenceGroup toDomain(SentenceGroupPersistence persistence) {
    return SentenceGroup(
      id: persistence.id!,
      sentences: persistence.sentenceInstances.map(_toDomainSentenceInstance).toList(),
    );
  }

  static SentenceGroupPersistence toPersistence(SentenceGroup domain) {
    return SentenceGroupPersistence(
      id: domain.id,
      sentenceInstances: domain.sentences.map(_toPersistenceSentenceInstance).toList(),
    );
  }

  /// Builds a persistence copy with every sentence state reset.
  static SentenceGroupPersistence resetGroupProgress(
    SentenceGroupPersistence sentenceGroup,
  ) {
    return SentenceGroupPersistence(
      id: sentenceGroup.id,
      sentenceInstances: sentenceGroup.sentenceInstances
          .map(
            (instance) => SentenceInstancePersistence(
              id: instance.id,
              contentId: instance.contentId,
              sentenceState: _toPersistenceSentenceState(SentenceState()),
            ),
          )
          .toList(),
    );
  }

  /// Builds a new sentence instance with its initial state.
  static SentenceInstancePersistence newInstance(int contentId) {
    return SentenceInstancePersistence(
      contentId: contentId,
      sentenceState: _toPersistenceSentenceState(SentenceState()),
    );
  }

  static SentenceState _toDomainSentenceState(SentenceStatePersistence persistence) {
    return SentenceState(
      shownCount: persistence.shownCount,
      accumulatedScore: persistence.accumulatedScore,
      isInLearning: persistence.isInLearning,
    );
  }

  static SentenceStatePersistence _toPersistenceSentenceState(SentenceState domain) {
    return SentenceStatePersistence(
      shownCount: domain.shownCount,
      accumulatedScore: domain.accumulatedScore,
      isInLearning: domain.isInLearning,
    );
  }

  static SentenceInstance _toDomainSentenceInstance(
    SentenceInstancePersistence persistence,
  ) {
    return SentenceInstance(
      id: persistence.id!,
      contentId: persistence.contentId,
      state: _toDomainSentenceState(persistence.sentenceState),
    );
  }

  static SentenceInstancePersistence _toPersistenceSentenceInstance(
    SentenceInstance domain,
  ) {
    return SentenceInstancePersistence(
      id: domain.id,
      contentId: domain.contentId,
      sentenceState: _toPersistenceSentenceState(domain.state),
    );
  }
}
