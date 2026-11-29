import 'package:psitta/infrastructure/persistence/models/content/content_persistence.dart';
import 'package:psitta/infrastructure/persistence/dao/content_dao.dart';
import 'package:psitta/application/models/content/field_definition.dart';
import 'package:psitta/infrastructure/persistence/dao/field_definition_dao.dart';
import 'package:psitta/infrastructure/persistence/models/field_definition/field_definition_persistence.dart';
import 'package:psitta/infrastructure/persistence/repositories/media_repository.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;
import 'package:test/test.dart';

import 'support/persistence_test_database.dart';

void main() {
  late PersistenceTestDatabase testDatabase;
  late sqlite.SqliteDatabase database;
  late ContentDao repository;
  late FieldDefinitionDao fieldDefinitionDao;

  setUp(() async {
    testDatabase = await PersistenceTestDatabase.create();
    database = testDatabase.database;
    repository = ContentDao(database);
    fieldDefinitionDao = FieldDefinitionDao(database);
  });

  tearDown(() => testDatabase.dispose());

  Future<int> createDefinition(
    FieldValueType valueType,
    FieldSide side,
  ) async {
    final id = await fieldDefinitionDao.insert(
      FieldDefinitionPersistence(valueType: valueType.name, side: side.name),
    );
    return id;
  }

  group('Legacy content DAO', () {
    test('round-trips typed text fields in display order', () async {
      final frontDefinition = await createDefinition(
        FieldValueType.text,
        FieldSide.front,
      );
      final backDefinition = await createDefinition(FieldValueType.html, FieldSide.back);
      final content = ContentPersistence(
        id: null,
        fieldValues: [
          FieldValuePersistence(
            id: null,
            fieldDefinitionId: backDefinition,
            textValue: '<strong>answer</strong>',
            displayOrder: 2,
          ),
          FieldValuePersistence(
            id: null,
            fieldDefinitionId: frontDefinition,
            textValue: 'question',
            displayOrder: 1,
          ),
        ],
      );

      final contentId = await repository.insert(content);
      final persisted = await repository.getById(contentId);

      expect(persisted, isNotNull);
      expect(persisted!.id, contentId);
      expect(persisted.fieldValues, hasLength(2));

      final frontField = persisted.fieldValues.first;
      expect(frontField.id, isNotNull);
      expect(frontField.displayOrder, 1);
      expect(frontField.fieldDefinitionId, frontDefinition);
      expect(frontField.textValue, 'question');

      final backField = persisted.fieldValues.last;
      expect(backField.id, isNotNull);
      expect(backField.displayOrder, 2);
      expect(backField.fieldDefinitionId, backDefinition);
      expect(backField.textValue, '<strong>answer</strong>');
    });

    test('persists media metadata and supports hash lookup', () async {
      final definition = await createDefinition(FieldValueType.image, FieldSide.front);
      final content = ContentPersistence(
        id: null,
        fieldValues: [
          FieldValuePersistence(
            id: null,
            fieldDefinitionId: definition,
            media: MediaPersistence(
                id: null,
                path: 'media/example.png',
                mimeType: 'image/png',
                size: 2048,
                sha256: 'image-sha256',
              ),
            displayOrder: 0,
          ),
        ],
      );

      final contentId = await repository.insert(content);
      final persisted = await repository.getById(contentId);
      final media = persisted!.fieldValues.single.media!;

      expect(media.id, isNotNull);
      expect(media.path, 'media/example.png');
      expect(media.mimeType, 'image/png');
      expect(media.size, 2048);
      expect(media.sha256, 'image-sha256');

      final byHash = await MediaRepository(database).getBySHA256('image-sha256');
      expect(byHash!.id, media.id);
      expect(byHash.path, media.path);
      expect(await MediaRepository(database).getBySHA256('unknown'), isNull);
    });

    test('update replaces the complete ordered field collection', () async {
      final firstDefinition = await createDefinition(
        FieldValueType.text,
        FieldSide.front,
      );
      final secondDefinition = await createDefinition(
        FieldValueType.text,
        FieldSide.back,
      );
      final contentId = await repository.insert(
        ContentPersistence(
          id: null,
          fieldValues: [
            FieldValuePersistence(
              id: null,
              fieldDefinitionId: firstDefinition,
              textValue: 'old',
              displayOrder: 0,
            ),
          ],
        ),
      );

      await repository.update(
        ContentPersistence(
          id: contentId,
          fieldValues: [
            FieldValuePersistence(
              id: null,
              fieldDefinitionId: secondDefinition,
              textValue: 'replacement',
              displayOrder: 0,
            ),
          ],
        ),
      );

      final persisted = await repository.getById(contentId);
      expect(persisted!.fieldValues, hasLength(1));
      expect(persisted.fieldValues.single.fieldDefinitionId, secondDefinition);
      expect(persisted.fieldValues.single.textValue, 'replacement');
    });

    test('insert rolls back the aggregate when a definition is missing', () async {
      const missingDefinition = 999;

      await expectLater(
        repository.insert(
          ContentPersistence(
            id: null,
            fieldValues: [
              FieldValuePersistence(
                id: null,
                fieldDefinitionId: missingDefinition,
                textValue: 'invalid',
                displayOrder: 0,
              ),
            ],
          ),
        ),
        throwsA(anything),
      );

      expect(await testDatabase.countRows('content'), 0);
      expect(await testDatabase.countRows('field_value'), 0);
    });

    test('delete cascades to field values', () async {
      final definition = await createDefinition(FieldValueType.text, FieldSide.front);
      final contentId = await repository.insert(
        ContentPersistence(
          id: null,
          fieldValues: [
            FieldValuePersistence(
              id: null,
              fieldDefinitionId: definition,
              textValue: 'value',
              displayOrder: 0,
            ),
          ],
        ),
      );

      await repository.delete(contentId);

      expect(await repository.getById(contentId), isNull);
      expect(await testDatabase.countRows('field_value'), 0);
    });
  });
}
