import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_exercise_history_dao.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

import 'package:psitta/domain/history/exercise_history_entry.dart';

import 'package:psitta/infrastructure/persistence/mappers/exercise_history_mapper.dart';

import 'package:psitta/utils/conversion/time_conversion.dart';

/// Exposes persisted answer history as domain entries.
class ExerciseHistoryRepository {
  final sqlite.SqliteDatabase database;

  ExerciseHistoryRepository(this.database);

  Future<List<ExerciseHistoryEntry>> getList({
    ExerciseProgressId? exerciseId,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    return database.readTransaction((tx) async {
      final entries = await BankExerciseHistoryDao().getList(
        tx,
        exerciseId: exerciseId,
        startDate: toIsoUtc(startDate),
        endDate: toIsoUtc(endDate),
      );
      return entries.map(ExerciseHistoryMapper.fromBankHistory).toList();
    });
  }

}
