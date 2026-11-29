import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_state.dart';
import 'package:psitta/infrastructure/persistence/mappers/bank_reference_mapper.dart';
import 'package:psitta/application/models/content/content.dart';
import 'package:psitta/application/models/content/field.dart';
import 'package:psitta/application/models/content/field_definition.dart';
import 'package:psitta/application/models/content/field_value.dart';
import 'package:psitta/application/models/content/media.dart';
import 'package:psitta/infrastructure/persistence/models/content/media_persistence.dart';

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
          definition: FieldDefinition(
            valueType: FieldValueType.fromString(field['value_type'] as String),
            side: FieldSide.fromString(field['side'] as String),
          ),
          value: value,
          displayOrder: field['display_order'] as int,
        ),
      );
    }
    return Content(id: ref, fields: fields);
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

}
