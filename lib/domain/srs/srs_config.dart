import 'package:psitta/domain/time/day_start.dart';

import 'fsrs_scheduler_config.dart';

export 'fsrs_scheduler_config.dart';

/// Session limits and learning day start used by the exercise/session layer.
class SRSConfig {
  /// Parameters used by the FSRS scheduler for reviews in this session.
  final FsrsSchedulerConfig fsrsScheduler;

  /// Start of the learning day, used to decide whether an interval reaches
  /// the next learning day.
  final DayStart dayStart;

  /// Maximum new exercises per type and due exercises per session.
  final int newCount;
  final int newSentenceCount;
  final int newCharacterCount;

  /// A negative value means that reviews are not capped per session.
  final int reviewCount;

  SRSConfig({
    FsrsSchedulerConfig? fsrsScheduler,
    this.dayStart = DayStart.defaultValue,
    this.newCount = 4,
    this.newSentenceCount = 3,
    this.newCharacterCount = 5,
    this.reviewCount = -1,
  }) : fsrsScheduler = fsrsScheduler ?? FsrsSchedulerConfig();

  SRSConfig copyWith({
    DayStart? dayStart,
    int? newCount,
    int? newSentenceCount,
    int? newCharacterCount,
    int? reviewCount,
  }) => SRSConfig(
    fsrsScheduler: fsrsScheduler,
    dayStart: dayStart ?? this.dayStart,
    newCount: newCount ?? this.newCount,
    newSentenceCount: newSentenceCount ?? this.newSentenceCount,
    newCharacterCount: newCharacterCount ?? this.newCharacterCount,
    reviewCount: reviewCount ?? this.reviewCount,
  );
}
