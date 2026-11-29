/// Defines the structure and rendering behavior of a content field.
class FieldDefinition {
  /// Legacy definition row ID; bank fields embed their definition directly.
  final int? id;
  final FieldValueType valueType;
  final FieldSide side;

  FieldDefinition({this.id, required this.valueType, required this.side});
}

enum FieldValueType {
  text,
  html,
  image,
  audio,
  video;

  static FieldValueType fromString(String string) {
    return FieldValueType.values.firstWhere((e) => e.name == string);
  }
}

enum FieldSide {
  front,
  back,
  both;

  static FieldSide fromString(String string) {
    return FieldSide.values.firstWhere((e) => e.name == string);
  }
}
