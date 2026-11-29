import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_entity_identity.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';

/// Converts numeric payload links into exact editorial references in a snapshot.
final class BankReferenceMapper {
  const BankReferenceMapper();

  static ExerciseId exercise(BankState state, int id) =>
      ExerciseId(_resolve(state, ExerciseIdentity(id)).value);

  static ContentId content(BankState state, int id) =>
      ContentId(_resolve(state, ContentIdentity(id)).value);

  static SentenceId sentence(BankState state, int id) =>
      SentenceId(_resolve(state, SentenceIdentity(id)).value);

  static SentenceGroupId sentenceGroup(BankState state, int id) =>
      SentenceGroupId(_resolve(state, SentenceGroupIdentity(id)).value);

  static BankChangeRef _resolve(BankState state, BankEntityIdentity<Object?> identity) {
    final ref = state.activeEntities[identity];
    if (ref == null) {
      throw StateError('Missing active ${identity.runtimeType}: ${identity.value}');
    }
    return ref;
  }
}
