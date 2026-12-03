import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psitta/infrastructure/persistence/release/release_bank_root.dart';
import 'package:psitta/infrastructure/persistence/release/release_content_importer.dart';

void main() {
  late ReleaseCorpus corpus;

  setUpAll(() async {
    corpus = await ReleaseContentImporter(loadAsset: (p) => File(p).readAsBytes()).load();
  });

  test('builds the root published in the bundled snapshot manifest', () async {
    final manifest =
        jsonDecode(await File('assets/database/manifest.json').readAsString()) as Map;
    final root = ReleaseBankRoot.fromCorpus(corpus);
    expect(root.commit.uid.value, manifest['bank_root_uid']);
    expect(ReleaseBankRoot.fromCorpus(corpus).changes.length, root.changes.length);
  });

  test('assigns exercise IDs by type in source order', () {
    final root = ReleaseBankRoot.fromCorpus(corpus);
    final exercises = [
      for (final change in root.changes)
        if (change.changeType == 'add exercise') change.payload,
    ];
    expect(exercises.length, 1297 + 1380 + 309);
    expect(exercises.first['exercise_type'], 'word');
    expect(exercises[1297]['exercise_type'], 'sentence');
    expect(exercises.last['exercise_type'], 'character');
    for (var index = 0; index < exercises.length; index++) {
      expect(exercises[index]['exercise_id'], index + 1);
      expect(exercises[index]['priority_order'], index + 1);
    }
  });

  test('rejects an empty sentence group', () {
    final broken = ReleaseCorpus(
      media: const {},
      words: const [],
      sentences: [
        {'instances': <Object>[]},
      ],
      characters: const [],
    );
    expect(() => ReleaseBankRoot.fromCorpus(broken), throwsFormatException);
  });
}
