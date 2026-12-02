import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:psitta/infrastructure/persistence/dao/content_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/exercise_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/field_definition_dao.dart';
import 'package:psitta/infrastructure/persistence/dao/sentence_group_dao.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/character_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/sentence_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/exercise/word_exercise_mapper.dart';
import 'package:psitta/infrastructure/persistence/mappers/sentence_mapper.dart';
import 'package:psitta/infrastructure/persistence/models/content/content_persistence.dart';
import 'package:psitta/infrastructure/persistence/models/field_definition/field_definition_persistence.dart';
import 'package:psitta/infrastructure/persistence/models/sentence/sentence_group_persistence.dart';
import 'package:psitta/utils/media_reference.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

typedef ReleaseAssetLoader = Future<Uint8List> Function(String path);

const _assetDirectory = 'assets/content/v0_3';
const _wordFile = 'word_exercises.jsonl.gz';
const _sentenceFile = 'sentence_exercises.jsonl.gz';
const _characterFile = 'character_exercises.jsonl.gz';

final class _PreparedV03Release {
  final Map<String, dynamic> media;
  final List<Map<String, dynamic>> words;
  final List<Map<String, dynamic>> sentences;
  final List<Map<String, dynamic>> characters;

  const _PreparedV03Release({
    required this.media,
    required this.words,
    required this.sentences,
    required this.characters,
  });
}

/// Installs the complete frozen v0.3 corpus, including its audio catalog.
///
/// New and migrated databases use the same importer. Replacing an existing
/// corpus is coordinated by [ReleaseContentMigration], which snapshots user
/// progress before clearing the legacy content tables.
final class ReleaseContentImporter {
  final sqlite.SqliteDatabase _database;
  final ReleaseAssetLoader _loadAsset;
  late final Future<_PreparedV03Release> _preparedRelease = _loadPreparedRelease();

  ReleaseContentImporter(this._database, {ReleaseAssetLoader? loadAsset})
    : _loadAsset = loadAsset ?? _loadBundledAsset;

  static Future<Uint8List> _loadBundledAsset(String path) async {
    final data = await rootBundle.load(path);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  /// Validates every release archive before a caller starts a destructive swap.
  Future<void> validateRelease() async {
    await _preparedRelease;
  }

  Future<bool> importIfEmpty() async {
    if (await _hasExercises()) return false;

    final prepared = await _preparedRelease;
    final words = prepared.words;
    final sentences = prepared.sentences;
    final characters = prepared.characters;

    return _database.writeTransaction((txn) async {
      if (await _hasExercisesIn(txn)) return false;

      await _insertMedia(txn, prepared.media);
      final contentDao = ContentDao(_database);
      final exerciseDao = ExerciseDao(_database);
      final definitionDao = FieldDefinitionDao(_database);
      final groupDao = SentenceGroupDao(_database);
      final frontId = await definitionDao.insertInTransaction(
        txn,
        FieldDefinitionPersistence(valueType: 'html', side: 'front'),
      );
      final backId = await definitionDao.insertInTransaction(
        txn,
        FieldDefinitionPersistence(valueType: 'html', side: 'back'),
      );

      Future<int> insertContent(Map<String, dynamic> row) {
        return contentDao.insertInTransaction(
          txn,
          ContentPersistence(
            fieldValues: [
              FieldValuePersistence(
                fieldDefinitionId: frontId,
                textValue: _html(row, 'front_html'),
                displayOrder: 0,
              ),
              FieldValuePersistence(
                fieldDefinitionId: backId,
                textValue: _html(row, 'back_html'),
                displayOrder: 0,
              ),
            ],
          ),
        );
      }

      // Insert by exercise type and source order. These deterministic orders
      // are the legacy-ID mapping used by the v0.3 progress migration.
      for (final word in words) {
        final contentId = await insertContent(word);
        await exerciseDao.insertInTransaction(
          txn,
          WordExerciseMapper.newWordExercise(contentId),
        );
      }
      for (final sentence in sentences) {
        final instances = <SentenceInstancePersistence>[];
        final seen = <String>{};
        for (final raw in _asList(sentence['instances'])) {
          final instance = _asMap(raw);
          final instanceId = instance['instance_id'];
          if (instanceId is! String || !seen.add(instanceId)) {
            throw const FormatException('Invalid or repeated sentence instance ID');
          }
          instances.add(SentenceMapper.newInstance(await insertContent(instance)));
        }
        if (instances.isEmpty) {
          throw const FormatException('Sentence group cannot be empty');
        }
        final groupId = await groupDao.insertSentenceGroupInTransaction(
          txn,
          SentenceGroupPersistence(sentenceInstances: instances),
        );
        await exerciseDao.insertInTransaction(
          txn,
          SentenceExerciseMapper.newSentenceExercise(
            groupId,
            (instances.length - 1) ~/ 2,
          ),
        );
      }
      for (final character in characters) {
        final contentId = await insertContent(character);
        await exerciseDao.insertInTransaction(
          txn,
          CharacterExerciseMapper.newCharacterExercise(contentId),
        );
      }
      return true;
    });
  }

  Future<_PreparedV03Release> _loadPreparedRelease() async {
    final manifest = _asMap(
      jsonDecode(utf8.decode(await _loadAsset('$_assetDirectory/manifest.json'))),
    );
    if (manifest['format_version'] != 1 || manifest['psitta_version'] != '0.3') {
      throw const FormatException('Unsupported v0.3 release manifest');
    }
    final counts = _asMap(manifest['counts']);
    final files = _asMap(manifest['html']);
    final words = await _readRows(_wordFile, _asMap(files['html/$_wordFile']));
    final sentences = await _readRows(
      _sentenceFile,
      _asMap(files['html/$_sentenceFile']),
    );
    final characters = await _readRows(
      _characterFile,
      _asMap(files['html/$_characterFile']),
    );
    final instanceCount = sentences.fold<int>(
      0,
      (sum, row) => sum + _asList(row['instances']).length,
    );
    if (words.length != counts['words'] ||
        instanceCount != counts['sentence_instances'] ||
        characters.length != counts['characters'] ||
        _asMap(manifest['media']).length != counts['audio_files']) {
      throw const FormatException('v0.3 content counts do not match the manifest');
    }
    _validateOrder(words, 'word_exercise', 'word');
    _validateOrder(sentences, 'sentence_exercise', 'sentence');
    _validateCharacterOrder(characters);
    _validateMediaReferences(manifest, words, sentences, characters);
    return _PreparedV03Release(
      media: _asMap(manifest['media']),
      words: words,
      sentences: sentences,
      characters: characters,
    );
  }

  Future<void> _insertMedia(
    sqlite.SqliteWriteContext txn,
    Map<String, dynamic> media,
  ) async {
    for (final entry in media.entries) {
      final hash = entry.key;
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
        throw FormatException('Invalid media SHA-256: $hash');
      }
      final metadata = _asMap(entry.value);
      final relativePath = metadata['path'];
      final mimeType = metadata['mime_type'];
      final size = metadata['size'];
      if (relativePath is! String ||
          !relativePath.startsWith('audio/') ||
          relativePath.split('/').any((part) => part == '..') ||
          mimeType != 'audio/ogg' ||
          size is! int ||
          size <= 0) {
        throw FormatException('Invalid v0.3 media metadata for $hash');
      }
      await txn.execute(
        '''
        INSERT INTO media (path, mime_type, size, sha256)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(sha256) DO NOTHING
        ''',
        ['asset://$_assetDirectory/$relativePath', mimeType, size, hash],
      );
    }
  }

  void _validateMediaReferences(
    Map<String, dynamic> manifest,
    List<Map<String, dynamic>> words,
    List<Map<String, dynamic>> sentences,
    List<Map<String, dynamic>> characters,
  ) {
    final media = _asMap(manifest['media']);
    final referenced = <String>{};
    for (final row in [...words, ...characters]) {
      referenced.addAll(mediaHashesInHtml(_html(row, 'front_html')));
      referenced.addAll(mediaHashesInHtml(_html(row, 'back_html')));
    }
    for (final row in sentences) {
      for (final raw in _asList(row['instances'])) {
        final instance = _asMap(raw);
        referenced.addAll(mediaHashesInHtml(_html(instance, 'front_html')));
        referenced.addAll(mediaHashesInHtml(_html(instance, 'back_html')));
      }
    }
    if (!referenced.containsAll(media.keys)) {
      throw const FormatException('The manifest contains unreferenced media files');
    }
    if (!media.keys.toSet().containsAll(referenced)) {
      final missing = referenced.difference(media.keys.toSet()).first;
      throw FormatException('HTML references media missing from manifest: $missing');
    }
  }

  Future<bool> _hasExercises() => _database.readTransaction(_hasExercisesIn);

  Future<bool> _hasExercisesIn(sqlite.SqliteReadContext txn) async =>
      (await txn.getAll('SELECT 1 FROM exercise LIMIT 1')).isNotEmpty;

  Future<List<Map<String, dynamic>>> _readRows(
    String fileName,
    Map<String, dynamic> metadata,
  ) async {
    final assetPath = '$_assetDirectory/html/$fileName';
    final compressed = await _loadAsset(assetPath);
    if (sha256.convert(compressed).toString() != metadata['sha256']) {
      throw FormatException('Release content checksum mismatch: $fileName');
    }
    final decoded = gzip.decode(compressed);
    if (sha256.convert(decoded).toString() != metadata['jsonl_sha256']) {
      throw FormatException('Release JSONL checksum mismatch: $fileName');
    }
    final rows = const LineSplitter()
        .convert(utf8.decode(decoded))
        .where((line) => line.isNotEmpty)
        .map((line) => _asMap(jsonDecode(line)))
        .toList();
    if (rows.length != metadata['exercise_count']) {
      throw FormatException('Release exercise count mismatch: $fileName');
    }
    return rows;
  }

  void _validateOrder(List<Map<String, dynamic>> rows, String kind, String prefix) {
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      if (row['kind'] != kind ||
          row['order'] != index + 1 ||
          row['exercise_id'] != '$prefix-${(index + 1).toString().padLeft(4, '0')}') {
        throw FormatException('Invalid $kind order at index $index');
      }
    }
  }

  void _validateCharacterOrder(List<Map<String, dynamic>> rows) {
    final ids = <String>{};
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      if ((row['kind'] != 'character_exercise' && row['kind'] != 'word_exercise') ||
          row['order'] != index + 1 ||
          row['exercise_id'] is! String ||
          !ids.add(row['exercise_id'] as String)) {
        throw FormatException('Invalid character exercise order at index $index');
      }
    }
  }

  static Map<String, dynamic> _asMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    throw const FormatException('Expected a JSON object in v0.3 release content');
  }

  static List<dynamic> _asList(Object? value) {
    if (value is List<dynamic>) return value;
    throw const FormatException('Expected a JSON array in v0.3 release content');
  }

  static String _html(Map<String, dynamic> row, String key) {
    final value = row[key];
    if (value is String && value.isNotEmpty) return value;
    throw FormatException('Missing $key in v0.3 release content');
  }
}
