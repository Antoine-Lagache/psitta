import 'package:sqlite_async/sqlite_async.dart' as sqlite;

import 'package:psitta/application/models/content/content.dart';
import 'package:psitta/application/models/content/media.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/infrastructure/persistence/dao/bank_change_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/media_dao.dart';

import 'package:psitta/infrastructure/persistence/mappers/content_mapper.dart';

/// Persists application content while hiding normalized field storage.
class ContentRepository {
  final sqlite.SqliteDatabase database;

  ContentRepository(this.database);

  /// Reads an exact editorial snapshot, including snapshots inherited from older commits.
  /// No ancestry scan is needed: the caller has already resolved the ContentId.
  Future<Content?> getById(ContentId id) {
    return database.readTransaction((tx) => getByIdInTransaction(tx, id));
  }

  Future<Content?> getByIdInTransaction(
    sqlite.SqliteReadContext tx,
    ContentId id,
  ) async {
    final change = await BankChangeDao().getById(
      tx,
      BankChangeRef(commitUid: id.commitUid, changeId: id.changeId),
    );
    if (change == null) return null;
    if (change.changeType != 'add content') {
      throw StateError('Reference $id does not identify content');
    }
    final mediaBySha = <String, Media>{};
    for (final raw in change.payload['fields'] as List) {
      final sha = (raw as Map<String, Object?>)['media_sha256'] as String?;
      if (sha == null || mediaBySha.containsKey(sha)) continue;
      final media = await MediaDao(database).getBySHA256InTransaction(tx, sha);
      if (media == null) throw StateError('Missing media: $sha');
      mediaBySha[sha] = ContentMapper.mediaToDomain(media);
    }
    return ContentMapper.fromBankChange(change: change, mediaBySha: mediaBySha);
  }

}
