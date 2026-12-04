import 'package:psitta/infrastructure/persistence/repositories/learning_bank_repository.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/session_profile.dart';
import 'package:psitta/domain/srs/srs_state.dart';
import 'package:psitta/infrastructure/persistence/dao/exercise_progress_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/learning_bank_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/srs_state_dao.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

/// Authors test definitions in a single draft and installs local progression.
/// No legacy tables or runtime editorial-write API are needed.
final class BankFixture {
  final sqlite.SqliteDatabase database;
  final root = CommitUid('fixture-root');
  late final LearningBankId bankId;
  int _nextId = 1;

  BankFixture(this.database);

  Future<void> initialize() async {
    await database.writeTransaction((tx) async {
      await LearningBankRepository(database).insertCommit(
        tx,
        commit: BankCommit(uid: root, parentUid: null, isFrozen: false),
        changes: [
          _change(0, 'add learning bank', {
            'name': 'Fixture',
            'source_language': 'en',
            'target_language': 'ja',
          }),
        ],
      );
      bankId = await LearningBankDao().insert(tx, root);
    });
  }

  BankChange _change(int id, String type, Map<String, Object?> payload) => BankChange(
    ref: BankChangeRef(commitUid: root, changeId: id),
    previousChangeRef: null,
    changeType: type,
    payload: payload,
  );

  /// Defines a single active custom profile with [values].
  Future<void> addCustomProfile(SessionProfileValues values) async {
    await database.writeTransaction((tx) async {
      final profile = _nextId++;
      final list = _nextId++;
      await LearningBankRepository(database).appendChanges(tx, root, [
        _change(
          profile,
          'add session profile',
          SessionProfile(
            id: SessionProfile.customId,
            title: 'Custom',
            values: values,
          ).toPayload(),
        ),
        _change(list, 'add session profile list', {
          'profile_ids': [SessionProfile.customId],
          'active_profile_id': SessionProfile.customId,
        }),
      ]);
    });
  }

  Future<ExerciseProgressId> addExercise(
    String type, {
    int trainingCountMax = 0,
    int sentenceCount = 1,
  }) async {
    return database.writeTransaction((tx) async {
      final changes = <BankChange>[];
      final content = _nextId++;
      changes.add(_change(content, 'add content', {'content_id': content, 'fields': []}));
      final payload = <String, Object?>{
        'exercise_type': type,
        'training_count_max': trainingCountMax,
      };
      if (type == 'sentence') {
        final sentences = <int>[];
        for (var i = 0; i < sentenceCount; i++) {
          final sentence = _nextId++;
          sentences.add(sentence);
          changes.add(
            _change(sentence, 'add sentence', {
              'sentence_id': sentence,
              'content_id': content,
            }),
          );
        }
        final group = _nextId++;
        changes.add(
          _change(group, 'add sentence group', {
            'sentence_group_id': group,
            'sentence_ids': sentences,
          }),
        );
        payload['sentence_group_id'] = group;
      } else {
        payload['content_id'] = content;
      }
      final id = _nextId++;
      payload['exercise_id'] = id;
      payload['priority_order'] = id;
      changes.add(_change(id, 'add exercise', payload));
      await LearningBankRepository(database).appendChanges(tx, root, changes);
      final progress = await ExerciseProgressDao().insert(
        tx,
        bankId,
        ExerciseId((root, id)),
      );
      await SrsStateDao().insert(tx, progress, SRSState(exerciseId: progress));
      return progress;
    });
  }
}
