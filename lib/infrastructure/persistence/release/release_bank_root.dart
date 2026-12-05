import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/domain/learning_bank/bank_change.dart';
import 'package:psitta/domain/learning_bank/bank_commit.dart';
import 'package:psitta/domain/learning_bank/session_profile.dart';
import 'package:psitta/infrastructure/persistence/release/release_content_importer.dart';

/// The official frozen root commit built from the packaged v0.3 corpus.
///
/// The mapping is pure and deterministic: every device derives the same
/// changes and the same commit UID from the same corpus. Entity IDs are
/// assigned in source order (words, then sentence groups, then characters),
/// which preserves the pedagogical order used since 0.1. The UID hashes the
/// ordered changes, including metadata, session profiles and media references.
final class ReleaseBankRoot {
  /// Session profiles in display order; the first one is initially active.
  static final sessionProfiles = List<SessionProfile>.unmodifiable([
    _profile('kana_learning', 'Kana learning', character: 7, word: 3, sentence: 0),
    _profile('first_sentences', 'First sentences', character: 0, word: 8, sentence: 2),
    _profile(
      'advanced_learning',
      'Advanced learning',
      character: 0,
      word: 6,
      sentence: 4,
    ),
    const SessionProfile(
      id: SessionProfile.customId,
      title: 'Custom',
      values: SessionProfileValues.defaults,
    ),
  ]);

  static SessionProfile _profile(
    String id,
    String title, {
    required int character,
    required int word,
    required int sentence,
  }) => SessionProfile(
    id: id,
    title: title,
    values: SessionProfileValues.defaults.copyWith(
      newCounts: {'character': character, 'word': word, 'sentence': sentence},
    ),
  );

  final BankCommit commit;
  final List<BankChange> changes;

  ReleaseBankRoot._(this.commit, this.changes);

  factory ReleaseBankRoot.fromCorpus(ReleaseCorpus corpus) {
    final drafts = [..._metadata(), ..._content(corpus)];
    final serialized = jsonEncode({
      'format_version': 1,
      'changes': [
        for (var index = 0; index < drafts.length; index++)
          {
            'change_id': index,
            'change_type': drafts[index].type,
            'payload': drafts[index].payload,
          },
      ],
    });
    final uid = CommitUid('psitta-root-${sha256.convert(utf8.encode(serialized))}');
    final changes = List<BankChange>.unmodifiable([
      for (var index = 0; index < drafts.length; index++)
        BankChange(
          ref: BankChangeRef(commitUid: uid, changeId: index),
          previousChangeRef: null,
          changeType: drafts[index].type,
          payload: drafts[index].payload,
        ),
    ]);
    final commit = BankCommit(uid: uid, parentUid: null, isFrozen: true);
    commit.validateChanges(changes);
    return ReleaseBankRoot._(commit, changes);
  }

  static List<_Draft> _metadata() => [
    const _Draft('add learning bank', {
      'source_language': 'en',
      'target_language': 'ja',
      'name': 'Japanese',
      'description': 'Japanese vocabulary, sentences and kana.',
    }),
    for (final profile in sessionProfiles)
      _Draft('add session profile', profile.toPayload()),
    _Draft(
      'add session profile list',
      SessionProfileList(
        profileIds: [for (final profile in sessionProfiles) profile.id],
        activeProfileId: sessionProfiles.first.id,
      ).toPayload(),
    ),
  ];

  /// Emits referenced entities before those pointing to them, each kind in
  /// ID order, so change IDs are stable.
  static List<_Draft> _content(ReleaseCorpus corpus) {
    final contents = <_Draft>[];
    final sentences = <_Draft>[];
    final groups = <_Draft>[];
    final exercises = <_Draft>[];
    var nextContentId = 1;
    var nextSentenceId = 1;
    var nextGroupId = 1;
    var nextExerciseId = 1;

    int addContent(Map<String, dynamic> row) {
      final id = nextContentId++;
      contents.add(
        _Draft('add content', {
          'content_id': id,
          'fields': [
            _htmlField('front', _html(row, 'front_html')),
            _htmlField('back', _html(row, 'back_html')),
          ],
        }),
      );
      return id;
    }

    void addExercise(String type, int trainingCountMax, String link, int linkedId) {
      final id = nextExerciseId++;
      exercises.add(
        _Draft('add exercise', {
          'exercise_id': id,
          'exercise_type': type,
          'priority_order': id,
          'training_count_max': trainingCountMax,
          link: linkedId,
        }),
      );
    }

    for (final word in corpus.words) {
      addExercise('word', 0, 'content_id', addContent(word));
    }
    for (final group in corpus.sentences) {
      final instances = group['instances'];
      if (instances is! List || instances.isEmpty) {
        throw const FormatException('Sentence group cannot be empty');
      }
      final instanceIds = <String>{};
      final sentenceIds = <int>[];
      for (final raw in instances) {
        if (raw is! Map<String, dynamic>) {
          throw const FormatException('Expected a sentence instance object');
        }
        final instanceId = raw['instance_id'];
        if (instanceId is! String || !instanceIds.add(instanceId)) {
          throw const FormatException('Invalid or repeated sentence instance ID');
        }
        final sentenceId = nextSentenceId++;
        sentences.add(
          _Draft('add sentence', {
            'sentence_id': sentenceId,
            'content_id': addContent(raw),
          }),
        );
        sentenceIds.add(sentenceId);
      }
      final groupId = nextGroupId++;
      groups.add(
        _Draft('add sentence group', {
          'sentence_group_id': groupId,
          'sentence_ids': sentenceIds,
        }),
      );
      // Sentence groups keep their 0.2 training budget: half the alternatives.
      addExercise('sentence', (instances.length - 1) ~/ 2, 'sentence_group_id', groupId);
    }
    for (final character in corpus.characters) {
      addExercise('character', 0, 'content_id', addContent(character));
    }

    final media = [
      for (final sha256 in corpus.media.keys.toList()..sort())
        _Draft('add media', _mediaPayload(sha256, corpus.media[sha256])),
    ];
    return [...media, ...contents, ...sentences, ...groups, ...exercises];
  }

  static Map<String, Object?> _htmlField(String side, String html) => {
    'value_type': 'html',
    'side': side,
    'display_order': 0,
    'text_value': html,
  };

  static Map<String, Object?> _mediaPayload(String sha256, Object? metadata) {
    if (metadata is! Map<String, dynamic> || metadata['path'] is! String) {
      throw FormatException('Invalid media metadata for $sha256');
    }
    return {
      'sha256': sha256,
      'filename': (metadata['path'] as String).split('/').last,
      'mime_type': metadata['mime_type'],
      'size': metadata['size'],
    };
  }

  static String _html(Map<String, dynamic> row, String key) {
    final value = row[key];
    if (value is String && value.isNotEmpty) return value;
    throw FormatException('Missing $key in v0.3 release content');
  }
}

final class _Draft {
  final String type;
  final Map<String, Object?> payload;

  const _Draft(this.type, this.payload);
}
