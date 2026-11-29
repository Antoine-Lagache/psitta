import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';
import 'package:psitta/application/models/content/content.dart';
import 'package:psitta/application/models/content/field.dart';
import 'package:psitta/application/models/content/field_definition.dart';
import 'package:psitta/application/models/content/field_value.dart';
import 'package:psitta/application/models/content/media.dart';
import 'package:psitta/infrastructure/persistence/models/content/content_persistence.dart';
import 'package:psitta/infrastructure/persistence/models/field_definition/field_definition_persistence.dart';

/// Translates content aggregates between application and persistence models.
class ContentMapper {
  const ContentMapper();

  static Content fromBankChange({
    required BankChange change,
    BankState? state,
    required Map<String, Media> mediaBySha,
  }) {
    if (change.changeType != 'add content') {
      throw ArgumentError('Expected a content definition');
    }
    final id = change.payload['content_id'] as int;
    final ref = ContentId(change.ref.value);
    if (state != null && BankReferenceMapper.content(state, id) != ref) {
      throw ArgumentError('Content definition is not active');
    }
    final fields = <Field>[];
    for (final raw in change.payload['fields'] as List) {
      final field = raw as Map<String, Object?>;
      final text = field['text_value'];
      final sha = field['media_sha256'];
      if ((text == null) == (sha == null)) {
        throw ArgumentError('A field requires exactly one value');
      }
      final FieldValue value;
      if (text != null) {
        value = TextFieldValue(text as String);
      } else {
        final media = mediaBySha[sha];
        if (media == null) throw StateError('Missing media: $sha');
        value = MediaFieldValue(media);
      }
      fields.add(
        Field(
          id: null,
          definition: FieldDefinition(
            valueType: FieldValueType.fromString(field['value_type'] as String),
            side: FieldSide.fromString(field['side'] as String),
          ),
          value: value,
          displayOrder: field['display_order'] as int,
        ),
      );
    }
    return Content(id: id, editorialId: ref, fields: fields);
  }

  static ContentPersistence contentToPersistence(Content domain) {
    return ContentPersistence(
      id: domain.id,
      fieldValues: domain.fields.map(fieldToPersistence).toList(),
    );
  }

  static Content contentToDomain(
    ContentPersistence persitence,
    Map<int, FieldDefinitionPersistence> definitions,
  ) {
    final List<Field> fields = [];

    for (final value in persitence.fieldValues) {
      final definition = definitions[value.fieldDefinitionId];

      if (definition == null) {
        throw StateError("fieldDefinitionPersistence missing in Map");
      }

      fields.add(fieldToDomain(value, definition));
    }

    return Content(id: persitence.id, fields: fields);
  }

  static FieldValuePersistence fieldToPersistence(Field domain) {
    switch (domain.value) {
      case TextFieldValue text:
        return FieldValuePersistence(
          id: domain.id,
          fieldDefinitionId: domain.definition.id!,
          textValue: text.value,
          media: null,
          displayOrder: domain.displayOrder,
        );
      case MediaFieldValue media:
        return FieldValuePersistence(
          id: domain.id,
          fieldDefinitionId: domain.definition.id!,
          textValue: null,
          media: mediaToPersistence(media.media),
          displayOrder: domain.displayOrder,
        );
    }
  }

  static Field fieldToDomain(
    FieldValuePersistence fieldValuePersistence,
    FieldDefinitionPersistence fieldDefinitionPersistence,
  ) {
    return Field(
      id: fieldValuePersistence.id,
      definition: definitionToDomain(fieldDefinitionPersistence),
      value: _fieldValueToDomain(fieldValuePersistence),
      displayOrder: fieldValuePersistence.displayOrder,
    );
  }

  static FieldDefinitionPersistence definitionToPersistence(FieldDefinition domain) {
    return FieldDefinitionPersistence(
      id: domain.id,
      valueType: domain.valueType.name,
      side: domain.side.name,
    );
  }

  static FieldDefinition definitionToDomain(FieldDefinitionPersistence persistence) {
    return FieldDefinition(
      id: persistence.id!,
      valueType: FieldValueType.fromString(persistence.valueType),
      side: FieldSide.fromString(persistence.side),
    );
  }

  static MediaPersistence mediaToPersistence(Media mediaDomain) {
    return MediaPersistence(
      id: mediaDomain.id,
      path: mediaDomain.path,
      mimeType: mediaDomain.mimeType,
      size: mediaDomain.size,
      sha256: mediaDomain.sha256,
    );
  }

  static Media mediaToDomain(MediaPersistence mediaPersistence) {
    return Media(
      id: mediaPersistence.id,
      path: mediaPersistence.path,
      mimeType: mediaPersistence.mimeType,
      size: mediaPersistence.size,
      sha256: mediaPersistence.sha256,
    );
  }

  static FieldValue _fieldValueToDomain(FieldValuePersistence persistence) {
    if (persistence.textValue == null && persistence.media != null) {
      return MediaFieldValue(mediaToDomain(persistence.media!));
    } else if (persistence.textValue != null && persistence.media == null) {
      return TextFieldValue(persistence.textValue!);
    }

    throw StateError(
      "FieldValuePersistence must have a textValue or a media but not both",
    );
  }
}
