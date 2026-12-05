import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/application/models/content/field_value.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/infrastructure/persistence/repositories/content_repository.dart';
import 'package:test/test.dart';

import 'support/persistence_test_database.dart';

void main() {
  late PersistenceTestDatabase db;
  late ContentRepository repository;
  final root = CommitUid('root');
  final head = CommitUid('head');
  final id = ContentId((root, 1));

  BankChange change(CommitUid uid, int id, String type, Map<String, Object?> payload) =>
      BankChange(
        ref: BankChangeRef(commitUid: uid, changeId: id),
        previousChangeRef: null,
        changeType: type,
        payload: payload,
      );

  setUp(() async {
    db = await PersistenceTestDatabase.createTarget();
    repository = ContentRepository(db.database);
    await db.database.writeTransaction((tx) async {
      await LearningBankRepository(db.database).insertCommit(
        tx,
        commit: BankCommit(uid: root, parentUid: null, isFrozen: true),
        changes: [
          change(root, 0, 'add learning bank', {
            'source_language': 'en',
            'target_language': 'ja',
            'name': 'Test',
          }),
          change(root, 1, 'add content', {
            'content_id': 7,
            'fields': [
              {
                'value_type': 'html',
                'side': 'front',
                'display_order': 0,
                'text_value': '<b>question</b>',
              },
              {
                'value_type': 'audio',
                'side': 'back',
                'display_order': 1,
                'media_sha256': 'hash',
              },
            ],
          }),
          change(root, 2, 'add media', {
            'sha256': 'hash',
            'filename': 'audio.ogg',
            'mime_type': 'audio/ogg',
            'size': 5,
          }),
        ],
      );
      await LearningBankRepository(db.database).insertCommit(
        tx,
        commit: BankCommit(uid: head, parentUid: root, isFrozen: true),
        changes: [
          change(head, 1, 'add content', {'content_id': 8, 'fields': []}),
        ],
      );
      await tx.execute(
        "INSERT INTO media VALUES (1, 'audio.ogg', 'audio/ogg', 5, 'hash')",
      );
    });
  });

  tearDown(() => db.dispose());

  test('loads exact content and local media without legacy content rows', () async {
    final content = (await repository.getById(id))!;
    expect(content.id, id);
    expect((content.fields.first.value as TextFieldValue).value, '<b>question</b>');
    final media = (content.fields.last.value as MediaFieldValue).media;
    expect(media.path, 'audio.ogg');
    expect(media.sha256, 'hash');
    expect((await repository.getById(ContentId((head, 1))))!.fields, isEmpty);
    expect(await repository.getById(ContentId((root, 99))), isNull);
  });

  test('rejects references to other entity types and missing media', () async {
    await expectLater(repository.getById(ContentId((root, 0))), throwsStateError);
    await db.database.execute('DELETE FROM media');
    await expectLater(repository.getById(id), throwsStateError);
  });
}
