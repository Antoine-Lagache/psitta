import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psitta/infrastructure/persistence/release/release_content_importer.dart';
import 'package:psitta/infrastructure/persistence/release/release_content_migration.dart';
import 'package:sqlite_async/sqlite_async.dart' as sqlite;

import 'support/persistence_test_database.dart';

ReleaseContentMigration _migration(
  sqlite.SqliteDatabase database, {
  ReleaseAssetLoader? loadAsset,
}) => ReleaseContentMigration(
  database,
  importer: ReleaseContentImporter(loadAsset: loadAsset ?? (p) => File(p).readAsBytes()),
);

Future<Map<int, ({String front, String back})>> _contents(
  sqlite.SqliteDatabase database,
) async {
  final rows = await database.getAll(
    "SELECT payload_json FROM bank_change WHERE change_type = 'add content'",
  );
  final result = <int, ({String front, String back})>{};
  for (final row in rows) {
    final payload = jsonDecode(row['payload_json'] as String) as Map;
    final fields = (payload['fields'] as List).cast<Map>();
    String side(String name) =>
        fields.singleWhere((field) => field['side'] == name)['text_value'] as String;
    result[payload['content_id'] as int] = (front: side('front'), back: side('back'));
  }
  return result;
}

Future<List<Map>> _payloads(sqlite.SqliteDatabase database, String type) async => [
  for (final row in await database.getAll(
    'SELECT payload_json FROM bank_change WHERE change_type = ? ORDER BY change_id',
    [type],
  ))
    jsonDecode(row['payload_json'] as String) as Map,
];

void main() {
  test('fresh install creates the v0.3 bank, audio catalog and progress once', () async {
    final db = await PersistenceTestDatabase.create();
    try {
      expect(await _migration(db.database).migrateIfNeeded(), isTrue);

      Future<int> changes(String type) async =>
          (await db.database.get(
                'SELECT COUNT(*) AS n FROM bank_change WHERE change_type = ?',
                [type],
              ))['n']
              as int;
      expect(await db.countRows('learning_bank'), 1);
      expect(await db.countRows('bank_commit'), 1);
      expect(await changes('add exercise'), 2986);
      expect(await changes('add sentence group'), 1380);
      expect(await changes('add sentence'), 3452);
      expect(await changes('add content'), 5058);
      expect(await changes('add media'), 4905);
      expect(await db.countRows('media'), 4905);
      expect(await db.countRows('exercise_progress'), 2986);
      expect(await db.countRows('srs_state'), 2986);
      expect(
        (await db.database.get(
          "SELECT COUNT(*) AS n FROM media WHERE path NOT LIKE 'asset://assets/content/v0_3/audio/%.ogg'",
        ))['n'],
        0,
      );

      final contents = await _contents(db.database);
      final exercises = await _payloads(db.database, 'add exercise');
      final firstWord = exercises.first;
      expect(firstWord['exercise_type'], 'word');
      expect(contents[firstWord['content_id']]!.front, contains('バス'));
      expect(contents[firstWord['content_id']]!.back, contains('bus'));
      expect(contents[firstWord['content_id']]!.back, contains('psitta://media/'));

      final adaptedWords = [
        for (final exercise in exercises.where((e) => e['exercise_type'] == 'word'))
          contents[exercise['content_id']]!.back,
      ].where((back) => back.contains('editorial adaptation')).toList();
      expect(adaptedWords, hasLength(10));
      expect(
        adaptedWords.every(
          (back) => back.contains(
            'Definitions: JMdict; sense selection and usage notes: ChatGPT',
          ),
        ),
        isTrue,
      );

      final groups = await _payloads(db.database, 'add sentence group');
      final sentenceContent = {
        for (final sentence in await _payloads(db.database, 'add sentence'))
          sentence['sentence_id'] as int: sentence['content_id'] as int,
      };
      final firstSentence = exercises[1297];
      expect(firstSentence['exercise_type'], 'sentence');
      final firstGroup = groups.singleWhere(
        (group) => group['sentence_group_id'] == firstSentence['sentence_group_id'],
      );
      final instances = (firstGroup['sentence_ids'] as List).cast<int>();
      expect(firstSentence['training_count_max'], (instances.length - 1) ~/ 2);
      final firstInstance = contents[sentenceContent[instances.first]]!;
      expect(firstInstance.front, contains('こんばんは。'));
      expect(firstInstance.back, contains('Good evening.'));

      final cards = [for (final id in sentenceContent.values) contents[id]!.back];
      expect(cards, hasLength(3452));
      expect(cards.every((card) => card.contains('Source: Tatoeba')), isTrue);
      expect(
        cards.every(
          (card) => 'https://tatoeba.org/en/sentences/show/'.allMatches(card).length == 2,
        ),
        isTrue,
      );
      final annotated = cards
          .where((card) => card.contains('Translation mismatch'))
          .toList();
      expect(annotated, hasLength(15));
      expect(
        annotated.every(
          (card) =>
              card.contains('Tatoeba translation') &&
              card.contains(
                'Suggested translation (AI-generated; not independently verified)',
              ),
        ),
        isTrue,
      );
      final letterCard = annotated.singleWhere(
        (card) => card.contains('I have been reading a book all morning.'),
      );
      expect(letterCard, contains('I was writing letters all morning.'));

      await db.reopen();
      expect(await _migration(db.database).migrateIfNeeded(), isFalse);
      expect(await db.countRows('exercise_progress'), 2986);
      expect(await db.countRows('bank_change'), greaterThan(2986));
    } finally {
      await db.dispose();
    }
  });

  test('invalid bundled data installs nothing', () async {
    final db = await PersistenceTestDatabase.create();
    try {
      final migration = _migration(
        db.database,
        loadAsset: (path) async {
          final bytes = await File(path).readAsBytes();
          if (path.endsWith('sentence_exercises.jsonl.gz')) bytes[0] ^= 1;
          return bytes;
        },
      );
      await expectLater(migration.migrateIfNeeded(), throwsFormatException);
      expect(await db.countRows('learning_bank'), 0);
      expect(await db.countRows('bank_change'), 0);
      expect(await db.countRows('media'), 0);
    } finally {
      await db.dispose();
    }
  });
}
