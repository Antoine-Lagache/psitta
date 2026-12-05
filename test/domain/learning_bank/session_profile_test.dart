import 'package:psitta/domain/learning_bank/session_profile.dart';
import 'package:test/test.dart';

void main() {
  test('missing values take the Kana learning defaults', () {
    final values = SessionProfileValues.fromJson({
      'new_counts': {'word': 9},
    });
    expect(values.newCountFor('word'), 9);
    expect(values.newCountFor('character'), 7);
    expect(values.newCountFor('sentence'), 0);
    expect(values.maxReviewCount, SessionProfileValues.unlimitedReviews);
    expect(values.hiddenExerciseTypes, isEmpty);
    expect(SessionProfileValues.fromJson(values.toJson()), values);
  });

  test('rejects invalid counts, types and duplicates', () {
    for (final json in [
      {
        'new_counts': {'word': -1},
      },
      {
        'new_counts': {'word': 1000000},
      },
      {
        'new_counts': {'audio': 1},
      },
      {'max_review_count': -2},
      {
        'hidden_exercise_types': ['word', 'word'],
      },
      {
        'hidden_exercise_types': ['audio'],
      },
    ]) {
      expect(
        () => SessionProfileValues.fromJson(json),
        throwsArgumentError,
        reason: '$json',
      );
    }
  });

  test('a profile list requires distinct IDs and a listed active profile', () {
    expect(
      () => SessionProfileList(profileIds: ['a', 'a'], activeProfileId: 'a'),
      throwsArgumentError,
    );
    expect(
      () => SessionProfileList(profileIds: ['a'], activeProfileId: 'b'),
      throwsArgumentError,
    );
    final list = SessionProfileList.fromPayload({
      'profile_ids': ['a', 'b'],
      'active_profile_id': 'a',
    });
    expect(list.withActive('b').toPayload(), {
      'profile_ids': ['a', 'b'],
      'active_profile_id': 'b',
    });
  });

  test('only the custom profile is editable', () {
    final payload = {'profile_id': 'custom', 'title': 'Custom'};
    expect(SessionProfile.fromPayload(payload).isEditable, isTrue);
    expect(
      SessionProfile.fromPayload({...payload, 'profile_id': 'kana_learning'}).isEditable,
      isFalse,
    );
    expect(() => SessionProfile.fromPayload({'profile_id': 'x'}), throwsArgumentError);
  });
}
