import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/application/models/content/field.dart';

/// Ordered, renderable fields referenced by one or more exercises.
class Content {
  /// Legacy row identity; null for content not yet inserted in the old schema.
  final int? id;

  /// Exact content definition; nullable only during the legacy transition.
  final ContentId? editorialId;

  final List<Field> fields;

  Content({required this.id, required this.fields, this.editorialId});
}
