import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/bank_entity_identity.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:test/test.dart';

void main() {
  final root = CommitUid('root');
  final head = CommitUid('head');
  final commits = [
    BankCommit(uid: root, parentUid: null, isFrozen: true),
    BankCommit(uid: head, parentUid: root, isFrozen: true),
  ];

  BankChange change(
    CommitUid uid,
    int id,
    String type,
    Map<String, Object?> payload, {
    BankChangeRef? previous,
  }) => BankChange(
    ref: BankChangeRef(commitUid: uid, changeId: id),
    previousChangeRef: previous,
    changeType: type,
    payload: payload,
  );

  test('snapshot keeps inherited, replaced and re-added references only', () async {
    final metadata = change(root, 0, 'add learning bank', {
      'source_language': 'en',
      'target_language': 'ja',
      'name': 'Test',
    });
    final word = change(root, 1, 'add exercise', {
      'exercise_id': 1,
      'exercise_type': 'word',
      'content_id': 1,
      'priority_order': 1,
      'training_count_max': 0,
    });
    final content = change(root, 2, 'add content', {'content_id': 1, 'fields': []});
    final media = change(root, 3, 'add media', {
      'sha256': 'a',
      'filename': 'audio.ogg',
      'mime_type': 'audio/ogg',
      'size': 5,
    });
    final removed = change(root, 4, 'add media', {
      'sha256': 'b',
      'filename': 'audio.ogg',
      'mime_type': 'audio/ogg',
      'size': 5,
    });
    final setting = change(root, 5, 'add session profile', {
      'profile_id': 'p',
      'title': 'Profile',
    });
    final replacement = change(head, 3, 'update session profile', {
      'profile_id': 'p',
      'title': 'Renamed',
    }, previous: setting.ref);
    final readded = change(head, 2, 'add media', {
      'sha256': 'a',
      'filename': 'audio.ogg',
      'mime_type': 'audio/ogg',
      'size': 5,
    });
    final loaded = <CommitUid>[];
    final state = await BankState.build(commits, (uid) async {
      loaded.add(uid);
      return uid == root
          ? [metadata, word, content, media, removed, setting]
          : [
              change(head, 0, 'remove media', {'sha256': 'a'}, previous: media.ref),
              change(head, 1, 'remove media', {'sha256': 'b'}, previous: removed.ref),
              readded,
              replacement,
            ];
    });
    expect(loaded, [root, head]);
    expect(state.headCommitUid, head);
    expect(state.commits, commits);
    expect(state.activeEntities, {
      const LearningBankIdentity(): metadata.ref,
      const ExerciseIdentity(1): word.ref,
      const ContentIdentity(1): content.ref,
      const MediaIdentity('a'): readded.ref,
      const SessionProfileIdentity('p'): replacement.ref,
    });
    expect(() => state.activeEntities.clear(), throwsUnsupportedError);
    expect(() => state.commits.clear(), throwsUnsupportedError);
  });

  test('rejects dangling references at each commit boundary', () async {
    await expectLater(
      BankState.build(
        [commits.first],
        (_) async => [
          change(root, 0, 'add learning bank', {
            'source_language': 'en',
            'target_language': 'ja',
            'name': 'Test',
          }),
          change(root, 1, 'add sentence', {'sentence_id': 1, 'content_id': 99}),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('rejects a mutable ancestor', () async {
    final draft = BankCommit(uid: root, parentUid: null, isFrozen: false);
    await expectLater(
      BankState.build(
        [draft, commits.last],
        (uid) async => [
          if (uid == root)
            change(root, 0, 'add learning bank', {
              'source_language': 'en',
              'target_language': 'ja',
              'name': 'Test',
            }),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('rejects missing ancestry and unordered changes', () async {
    await expectLater(BankState.build([], (_) async => []), throwsArgumentError);
    await expectLater(
      BankState.build([commits.last], (_) async => []),
      throwsArgumentError,
    );
    await expectLater(
      BankState.build([commits.first], (_) async {
        return [
          change(root, 2, 'add exercise', {
            'exercise_id': 1,
            'exercise_type': 'word',
            'content_id': 1,
            'priority_order': 1,
            'training_count_max': 0,
          }),
          change(root, 1, 'add content', {'content_id': 1, 'fields': []}),
        ];
      }),
      throwsArgumentError,
    );
  });
}
