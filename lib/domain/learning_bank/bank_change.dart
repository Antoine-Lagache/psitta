import 'dart:convert';

import '../identity/entity_id.dart';
import 'bank_entity_identity.dart';
import 'session_profile.dart';

/// One change to one logical entity, stored as a typed JSON payload.
///
/// The operation identifies the entity kind; the payload identifies its target.
final class BankChange {
  final BankChangeRef ref;
  final BankChangeRef? previousChangeRef;
  final String changeType;
  final Map<String, Object?> payload;

  BankChange({
    required this.ref,
    required this.previousChangeRef,
    required this.changeType,
    required Map<String, Object?> payload,
  }) : payload = _freezeJsonMap(payload) {
    if (previousChangeRef != null && previousChangeRef == ref) {
      throw ArgumentError('A change cannot be its own previous change');
    }
    if (previousChangeRef?.commitUid == ref.commitUid) {
      throw ArgumentError('A previous change must belong to an ancestor commit');
    }
    if (changeType.trim().isEmpty) {
      throw ArgumentError.value(changeType, 'changeType', 'Must not be empty');
    }
    getEntityIdentity();
    _validatePayload();
  }

  void _validatePayload() {
    if (changeType == 'add learning bank') {
      _requiredId('source_language');
      _requiredId('target_language');
      _requiredId('name');
      final description = payload['description'];
      if (description != null && description is! String) {
        throw ArgumentError('Bank description must be a string');
      }
    } else if (changeType == 'add exercise') {
      final type = _requiredId('exercise_type');
      _requiredInteger('priority_order');
      if (type == 'word' || type == 'character') {
        _requiredInteger('content_id');
      } else if (type == 'sentence') {
        _requiredInteger('sentence_group_id');
      } else {
        throw ArgumentError('Unsupported exercise type: $type');
      }
      final maximum = _requiredInteger('training_count_max');
      if (type == 'word' && maximum != 0) {
        throw ArgumentError('Word exercises cannot have additional training');
      }
    } else if (changeType == 'add sentence') {
      _requiredInteger('content_id');
    } else if (changeType == 'add sentence group') {
      final members = payload['sentence_ids'];
      if (members is! List ||
          members.any((id) => id is! int || id < 0) ||
          members.toSet().length != members.length) {
        throw ArgumentError('Sentence group requires distinct non-negative sentence IDs');
      }
    } else if (changeType == 'add content') {
      final fields = payload['fields'];
      if (fields is! List) throw ArgumentError('Content requires a field list');
      for (final field in fields) {
        if (field is! Map<String, Object?>) {
          throw ArgumentError('Content field must be an object');
        }
        final type = field['value_type'];
        final side = field['side'];
        final order = field['display_order'];
        final text = field['text_value'];
        final sha = field['media_sha256'];
        if (!const ['front', 'back', 'both'].contains(side) || order is! int) {
          throw ArgumentError('Invalid field side or display order');
        }
        if (type == 'text' || type == 'html') {
          if (text is! String || sha != null) {
            throw ArgumentError('Text and HTML fields require only a text value');
          }
        } else if (const ['image', 'audio', 'video'].contains(type)) {
          if (sha is! String || sha.trim().isEmpty || text != null) {
            throw ArgumentError('Media fields require only a media reference');
          }
        } else {
          throw ArgumentError('Unsupported field value type: $type');
        }
      }
    } else if (changeType == 'add media') {
      _requiredId('filename');
      _requiredId('mime_type');
      _requiredInteger('size');
    } else if (changeType == 'add session profile' ||
        changeType == 'update session profile') {
      SessionProfile.fromPayload(payload);
    } else if (changeType == 'add session profile list' ||
        changeType == 'update session profile list') {
      SessionProfileList.fromPayload(payload);
    }
  }

  BankEntityIdentity<Object?> getEntityIdentity() => switch (changeType) {
    'add learning bank' => const LearningBankIdentity(),
    'add exercise' => ExerciseIdentity(_requiredInteger('exercise_id')),
    'add sentence group' => SentenceGroupIdentity(_requiredInteger('sentence_group_id')),
    'add sentence' => SentenceIdentity(_requiredInteger('sentence_id')),
    'add content' => ContentIdentity(_requiredInteger('content_id')),
    'add media' || 'remove media' => MediaIdentity(_requiredId('sha256')),
    'add session profile' ||
    'update session profile' => SessionProfileIdentity(_requiredId('profile_id')),
    'add session profile list' ||
    'update session profile list' => const SessionProfileListIdentity(),
    _ => throw ArgumentError.value(changeType, 'changeType', 'Unsupported change type'),
  };

  int _requiredInteger(String key) {
    final value = payload[key];
    if (value is! int || value < 0) {
      throw ArgumentError.value(value, key, 'Must be a non-negative integer');
    }
    return value;
  }

  String _requiredId(String key) {
    final value = payload[key];
    if (value is! String || value.trim().isEmpty) {
      throw ArgumentError.value(value, key, 'Must be a non-empty string');
    }
    return value;
  }

  static Map<String, Object?> _freezeJsonMap(Map<String, Object?> value) {
    late final Object? decoded;
    try {
      decoded = jsonDecode(jsonEncode(value));
    } on JsonUnsupportedObjectError {
      throw ArgumentError('A change payload must contain only JSON values');
    }
    if (decoded is! Map<String, dynamic>) {
      throw ArgumentError('A change payload must encode as a JSON object');
    }
    return _freezeMap(decoded);
  }

  static Map<String, Object?> _freezeMap(Map<String, dynamic> value) =>
      Map<String, Object?>.unmodifiable({
        for (final entry in value.entries) entry.key: _freezeJson(entry.value),
      });

  static Object? _freezeJson(Object? value) {
    if (value == null || value is String || value is num || value is bool) {
      return value;
    }
    if (value is Map<String, dynamic>) return _freezeMap(value);
    if (value is List) {
      return List<Object?>.unmodifiable(value.map(_freezeJson));
    }
    throw ArgumentError('A change payload must contain only JSON values');
  }
}
