/// Session settings of one bank profile.
///
/// A payload may omit any field: the missing value takes the default below,
/// which is the "Kana learning" profile. Counts are keyed by exercise type.
final class SessionProfileValues {
  static const exerciseTypes = ['character', 'word', 'sentence'];
  static const unlimitedReviews = -1;
  static const maxCount = 999999;

  static const defaults = SessionProfileValues(
    newCounts: {'character': 7, 'word': 3, 'sentence': 0},
    maxReviewCount: unlimitedReviews,
    hiddenExerciseTypes: {},
  );

  final Map<String, int> newCounts;

  /// [unlimitedReviews] means no review limit.
  final int maxReviewCount;

  /// Exercise types whose sessions are not offered on the home screen.
  final Set<String> hiddenExerciseTypes;

  const SessionProfileValues({
    required this.newCounts,
    required this.maxReviewCount,
    required this.hiddenExerciseTypes,
  });

  int newCountFor(String exerciseType) =>
      newCounts[exerciseType] ?? defaults.newCounts[exerciseType] ?? 0;

  bool isHidden(String exerciseType) => hiddenExerciseTypes.contains(exerciseType);

  SessionProfileValues copyWith({
    Map<String, int>? newCounts,
    int? maxReviewCount,
    Set<String>? hiddenExerciseTypes,
  }) => SessionProfileValues(
    newCounts: newCounts ?? this.newCounts,
    maxReviewCount: maxReviewCount ?? this.maxReviewCount,
    hiddenExerciseTypes: hiddenExerciseTypes ?? this.hiddenExerciseTypes,
  );

  /// Validates a stored payload and completes it with the defaults.
  factory SessionProfileValues.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw ArgumentError('Profile values must be an object');
    }
    final counts = json['new_counts'] ?? const <String, Object?>{};
    if (counts is! Map<String, Object?>) {
      throw ArgumentError('Profile new counts must be an object');
    }
    final newCounts = Map.of(defaults.newCounts);
    for (final entry in counts.entries) {
      _requireExerciseType(entry.key);
      newCounts[entry.key] = _count(entry.value, 'new count', minimum: 0);
    }
    final hidden = json['hidden_exercise_types'] ?? const <Object?>[];
    if (hidden is! List || hidden.toSet().length != hidden.length) {
      throw ArgumentError('Hidden exercise types must be a list without duplicates');
    }
    for (final type in hidden) {
      _requireExerciseType(type);
    }
    return SessionProfileValues(
      newCounts: Map.unmodifiable(newCounts),
      maxReviewCount: json.containsKey('max_review_count')
          ? _count(json['max_review_count'], 'review count', minimum: unlimitedReviews)
          : defaults.maxReviewCount,
      hiddenExerciseTypes: Set.unmodifiable(hidden.cast<String>()),
    );
  }

  /// Always writes every field, so a stored profile is a complete snapshot.
  Map<String, Object?> toJson() => {
    'new_counts': {for (final type in exerciseTypes) type: newCountFor(type)},
    'max_review_count': maxReviewCount,
    'hidden_exercise_types': [
      for (final type in exerciseTypes)
        if (hiddenExerciseTypes.contains(type)) type,
    ],
  };

  static int _count(Object? value, String name, {required int minimum}) {
    if (value is! int || value < minimum || value > maxCount) {
      throw ArgumentError.value(value, name, 'Must be between $minimum and $maxCount');
    }
    return value;
  }

  static void _requireExerciseType(Object? type) {
    if (!exerciseTypes.contains(type)) {
      throw ArgumentError.value(type, 'exercise type', 'Unknown exercise type');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SessionProfileValues &&
      other.maxReviewCount == maxReviewCount &&
      exerciseTypes.every((type) => other.newCountFor(type) == newCountFor(type)) &&
      other.hiddenExerciseTypes.length == hiddenExerciseTypes.length &&
      other.hiddenExerciseTypes.containsAll(hiddenExerciseTypes);

  @override
  int get hashCode => Object.hash(
    maxReviewCount,
    Object.hashAll(exerciseTypes.map(newCountFor)),
    Object.hashAllUnordered(hiddenExerciseTypes),
  );
}

/// A named set of session settings within a bank.
///
/// [id] is stable within the bank; [title] is only displayed.
final class SessionProfile {
  /// The only profile the user may edit in 0.3.
  static const customId = 'custom';

  final String id;
  final String title;
  final SessionProfileValues values;

  const SessionProfile({required this.id, required this.title, required this.values});

  bool get isEditable => id == customId;

  factory SessionProfile.fromPayload(Map<String, Object?> payload) {
    final id = payload['profile_id'];
    final title = payload['title'];
    if (id is! String || id.trim().isEmpty) {
      throw ArgumentError('A profile requires a non-empty ID');
    }
    if (title is! String || title.trim().isEmpty) {
      throw ArgumentError('A profile requires a non-empty title');
    }
    return SessionProfile(
      id: id,
      title: title,
      values: SessionProfileValues.fromJson(
        payload['values'] ?? const <String, Object?>{},
      ),
    );
  }

  Map<String, Object?> toPayload() => {
    'profile_id': id,
    'title': title,
    'values': values.toJson(),
  };

  SessionProfile withValues(SessionProfileValues values) =>
      SessionProfile(id: id, title: title, values: values);
}

/// Display order of a bank's profiles and the one currently applied.
final class SessionProfileList {
  final List<String> profileIds;
  final String activeProfileId;

  SessionProfileList({required List<String> profileIds, required this.activeProfileId})
    : profileIds = List.unmodifiable(profileIds) {
    if (profileIds.isEmpty || profileIds.toSet().length != profileIds.length) {
      throw ArgumentError('A profile list requires distinct profile IDs');
    }
    if (!profileIds.contains(activeProfileId)) {
      throw ArgumentError('The active profile must be in the profile list');
    }
  }

  factory SessionProfileList.fromPayload(Map<String, Object?> payload) {
    final ids = payload['profile_ids'];
    final active = payload['active_profile_id'];
    if (ids is! List || ids.any((id) => id is! String || id.trim().isEmpty)) {
      throw ArgumentError('A profile list requires non-empty profile IDs');
    }
    if (active is! String) throw ArgumentError('Missing active profile');
    return SessionProfileList(profileIds: ids.cast<String>(), activeProfileId: active);
  }

  Map<String, Object?> toPayload() => {
    'profile_ids': profileIds,
    'active_profile_id': activeProfileId,
  };

  SessionProfileList withActive(String profileId) =>
      SessionProfileList(profileIds: profileIds, activeProfileId: profileId);
}

/// The resolved profiles of a bank, in display order.
final class SessionProfiles {
  final List<SessionProfile> profiles;
  final String activeProfileId;

  /// Profiles whose current values come from the local draft, not the bank.
  final Set<String> locallyModifiedIds;

  SessionProfiles({
    required List<SessionProfile> profiles,
    required this.activeProfileId,
    Set<String> locallyModifiedIds = const {},
  }) : profiles = List.unmodifiable(profiles),
       locallyModifiedIds = Set.unmodifiable(locallyModifiedIds);

  SessionProfile get active => profiles.firstWhere((p) => p.id == activeProfileId);

  SessionProfile? byId(String id) {
    for (final profile in profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }
}
