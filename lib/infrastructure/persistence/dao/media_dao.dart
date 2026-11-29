import 'package:sqlite_async/sqlite_async.dart' as sqlite;

import 'package:psitta/infrastructure/persistence/models/content/media_persistence.dart';

/// Stores local media metadata. A binary identity never changes.
final class MediaDao {
  Future<int> insert(sqlite.SqliteWriteContext tx, MediaPersistence media) async {
    if (media.id != null) {
      throw ArgumentError('Cannot insert an entity that already has an id');
    }
    final rows = await tx.execute(
      '''
      INSERT INTO media (path, mime_type, size, sha256)
      VALUES (?, ?, ?, ?) RETURNING id
      ''',
      [media.path, media.mimeType, media.size, media.sha256],
    );
    return rows.single['id'] as int;
  }

  Future<MediaPersistence?> getById(sqlite.SqliteReadContext tx, int id) async {
    final rows = await tx.getAll('SELECT * FROM media WHERE id = ?', [id]);
    return rows.isEmpty ? null : MediaPersistence.fromRow(rows.single);
  }

  Future<MediaPersistence?> getBySHA256(
    sqlite.SqliteReadContext tx,
    String sha256,
  ) async {
    final rows = await tx.getAll('SELECT * FROM media WHERE sha256 = ?', [sha256]);
    return rows.isEmpty ? null : MediaPersistence.fromRow(rows.single);
  }

  /// Relocates a file without changing its binary identity or metadata.
  Future<void> updatePath(sqlite.SqliteWriteContext tx, int id, String path) async {
    final rows = await tx.execute(
      'UPDATE media SET path = ? WHERE id = ? RETURNING id',
      [path, id],
    );
    if (rows.length != 1) throw StateError('Missing media: $id');
  }

  Future<void> delete(sqlite.SqliteWriteContext tx, int id) async {
    await tx.execute('DELETE FROM media WHERE id = ?', [id]);
  }
}
