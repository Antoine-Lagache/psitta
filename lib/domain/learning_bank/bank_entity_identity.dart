/// Identifies a change's logical target within a commit, not its SQL reference.
sealed class BankEntityIdentity<T> {
  final T value;

  const BankEntityIdentity(this.value);

  @override
  bool operator ==(Object other) =>
      other is BankEntityIdentity<T> &&
      runtimeType == other.runtimeType &&
      value == other.value;

  @override
  int get hashCode => Object.hash(runtimeType, value);
}

final class ExerciseIdentity extends BankEntityIdentity<int> {
  const ExerciseIdentity(super.value);
}

final class ContentIdentity extends BankEntityIdentity<int> {
  const ContentIdentity(super.value);
}

final class SentenceIdentity extends BankEntityIdentity<int> {
  const SentenceIdentity(super.value);
}

final class SentenceGroupIdentity extends BankEntityIdentity<int> {
  const SentenceGroupIdentity(super.value);
}

final class MediaIdentity extends BankEntityIdentity<String> {
  const MediaIdentity(super.value);
}

final class SessionProfileIdentity extends BankEntityIdentity<String> {
  const SessionProfileIdentity(super.value);
}

final class SessionProfileListIdentity extends BankEntityIdentity<Null> {
  const SessionProfileListIdentity() : super(null);
}

final class LearningBankIdentity extends BankEntityIdentity<Null> {
  const LearningBankIdentity() : super(null);
}
