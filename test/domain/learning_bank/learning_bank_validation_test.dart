import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/bank_entity_identity.dart';
import 'package:test/test.dart';

void main() {
  group('Learning bank domain validation', () {
    test('commit cannot be its own parent', () {
      final uid = CommitUid('commit-a');

      expect(
        () => BankCommit(uid: uid, parentUid: uid, isFrozen: false),
        throwsArgumentError,
      );
    });

    test('format version must be positive', () {
      expect(
        () => BankCommit(
          uid: CommitUid('commit-a'),
          parentUid: null,
          isFrozen: false,
          formatVersion: 0,
        ),
        throwsArgumentError,
      );
    });

    test('frozen commit cannot be edited', () {
      final commit = BankCommit(
        uid: CommitUid('commit-a'),
        parentUid: null,
        isFrozen: true,
      );

      expect(commit.ensureCanBeEdited, throwsStateError);
    });

    test('change reference cannot have a negative local ID', () {
      expect(
        () => BankChangeRef(commitUid: CommitUid('commit-a'), changeId: -1),
        throwsArgumentError,
      );
    });

    test('change cannot point to itself as its previous change', () {
      final ref = BankChangeRef(commitUid: CommitUid('commit-a'), changeId: 0);

      expect(
        () => BankChange(
          ref: ref,
          previousChangeRef: ref,
          changeType: 'add exercise',
          payload: const {
            'exercise_id': 1,
            'exercise_type': 'word',
            'content_id': 1,
            'priority_order': 1,
            'training_count_max': 0,
          },
        ),
        throwsArgumentError,
      );
    });

    test('change cannot point to another change in the same commit', () {
      final commitUid = CommitUid('commit-a');

      expect(
        () => BankChange(
          ref: BankChangeRef(commitUid: commitUid, changeId: 1),
          previousChangeRef: BankChangeRef(commitUid: commitUid, changeId: 0),
          changeType: 'add exercise',
          payload: const {
            'exercise_id': 1,
            'exercise_type': 'word',
            'content_id': 1,
            'priority_order': 1,
            'training_count_max': 0,
          },
        ),
        throwsArgumentError,
      );
    });

    test('change operation must not be blank', () {
      expect(
        () => BankChange(
          ref: BankChangeRef(commitUid: CommitUid('commit-a'), changeId: 0),
          previousChangeRef: null,
          changeType: '  ',
          payload: const {
            'exercise_id': 1,
            'exercise_type': 'word',
            'content_id': 1,
            'priority_order': 1,
            'training_count_max': 0,
          },
        ),
        throwsArgumentError,
      );
    });

    test('change payload accepts only JSON-compatible values', () {
      expect(
        () => BankChange(
          ref: BankChangeRef(commitUid: CommitUid('commit-a'), changeId: 0),
          previousChangeRef: null,
          changeType: 'add exercise',
          payload: {'invalid': Object()},
        ),
        throwsArgumentError,
      );
    });

    test('change payload must identify the target entity', () {
      BankChange createChange(Map<String, Object?> payload) => BankChange(
        ref: BankChangeRef(commitUid: CommitUid('commit-a'), changeId: 0),
        previousChangeRef: null,
        changeType: 'add exercise',
        payload: payload,
      );

      expect(() => createChange(const {}), throwsArgumentError);
      expect(() => createChange(const {'exercise_id': 1}), throwsArgumentError);
      expect(() => createChange(const {'exercise_id': -1}), throwsArgumentError);
      expect(() => createChange(const {'exercise_id': '1'}), throwsArgumentError);
      expect(() => createChange(const {'exercise_id': ''}), throwsArgumentError);
    });

    test('commit cannot contain two changes to one entity', () {
      final uid = CommitUid('commit-a');
      final commit = BankCommit(uid: uid, parentUid: null, isFrozen: false);
      BankChange change(int changeId) => BankChange(
        ref: BankChangeRef(commitUid: uid, changeId: changeId),
        previousChangeRef: null,
        changeType: 'add exercise',
        payload: const {
          'exercise_id': 1,
          'exercise_type': 'word',
          'content_id': 1,
          'priority_order': 1,
          'training_count_max': 0,
        },
      );

      expect(() => commit.validateChanges([change(0), change(1)]), throwsArgumentError);
    });

    test('only removal followed by addition may reuse an entity ID', () {
      final uid = CommitUid('commit-a');
      final commit = BankCommit(uid: uid, parentUid: null, isFrozen: false);
      BankChange change(int id, String type) => BankChange(
        ref: BankChangeRef(commitUid: uid, changeId: id),
        previousChangeRef: null,
        changeType: type,
        payload: const {
          'sha256': 'hash',
          'filename': 'audio.ogg',
          'mime_type': 'audio/ogg',
          'size': 5,
        },
      );

      final removal = change(0, 'remove media');
      final addition = change(1, 'add media');
      expect(() => commit.validateChanges([addition, removal]), returnsNormally);
      expect(
        () => commit.validateChanges([change(0, 'add media'), change(1, 'remove media')]),
        throwsArgumentError,
      );
      expect(
        () => commit.validateChanges([removal, addition, change(2, 'add media')]),
        throwsArgumentError,
      );
    });

    test('entity identity distinguishes kinds and setting profiles', () {
      final uid = CommitUid('commit-a');
      final commit = BankCommit(uid: uid, parentUid: null, isFrozen: false);
      BankChange change(int id, String type, Map<String, Object?> payload) => BankChange(
        ref: BankChangeRef(commitUid: uid, changeId: id),
        previousChangeRef: null,
        changeType: type,
        payload: payload,
      );

      final exercise = change(0, 'add exercise', {
        'exercise_id': 1,
        'exercise_type': 'word',
        'content_id': 1,
        'priority_order': 1,
        'training_count_max': 0,
      });
      final content = change(1, 'add content', {'content_id': 1, 'fields': []});
      final setting = change(2, 'add session profile', {
        'profile_id': 'default',
        'title': 'Default',
      });
      final other = change(3, 'add session profile', {
        'profile_id': 'custom',
        'title': 'Custom',
      });
      final update = change(4, 'update session profile', {
        'profile_id': 'default',
        'title': 'Default',
      });

      expect(exercise.getEntityIdentity(), const ExerciseIdentity(1));
      expect(content.getEntityIdentity(), const ContentIdentity(1));
      expect(setting.getEntityIdentity(), update.getEntityIdentity());
      expect(
        () => commit.validateChanges([exercise, content, setting, other]),
        returnsNormally,
      );
      expect(() => commit.validateChanges([setting, update]), throwsArgumentError);
      expect(() => commit.validateChanges([exercise, exercise]), throwsArgumentError);
    });

    test('typed identities have value equality and distinct entity kinds', () {
      final identities = <BankEntityIdentity<Object?>>{
        const ExerciseIdentity(1),
        const ContentIdentity(1),
        const SentenceIdentity(1),
        const SentenceGroupIdentity(1),
        const MediaIdentity('1'),
        const SessionProfileIdentity('1'),
        const SessionProfileListIdentity(),
        const LearningBankIdentity(),
      };
      expect(identities, hasLength(8));
      expect(identities.add(const ExerciseIdentity(1)), isFalse);
      expect(identities.add(const ExerciseIdentity(2)), isTrue);
      expect(identities.add(const LearningBankIdentity()), isFalse);
      expect(identities.add(const SessionProfileIdentity('2')), isTrue);
      expect(identities.add(const SessionProfileListIdentity()), isFalse);
      expect(const ExerciseIdentity(1).hashCode, const ExerciseIdentity(1).hashCode);
    });

    test('commit changes must belong to that commit', () {
      final commit = BankCommit(
        uid: CommitUid('commit-a'),
        parentUid: null,
        isFrozen: false,
      );
      final change = BankChange(
        ref: BankChangeRef(commitUid: CommitUid('commit-b'), changeId: 0),
        previousChangeRef: null,
        changeType: 'add exercise',
        payload: const {
          'exercise_id': 1,
          'exercise_type': 'word',
          'content_id': 1,
          'priority_order': 1,
          'training_count_max': 0,
        },
      );

      expect(() => commit.validateChanges([change]), throwsArgumentError);
    });
  });
}
