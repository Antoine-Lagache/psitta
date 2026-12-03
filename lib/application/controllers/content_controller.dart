import 'dart:io';

import 'package:psitta/domain/identity/entity_id.dart';
import 'package:psitta/application/models/content/content.dart';
import 'package:psitta/infrastructure/media/media_store.dart';
import 'package:psitta/infrastructure/persistence/repositories/content_repository.dart';
import 'package:psitta/infrastructure/persistence/repositories/media_repository.dart';

/// Provides application-level access to content and its media resources.
class ContentController {
  final ContentRepository _contentRepository;
  final MediaRepository _mediaRepository;
  final MediaStore _mediaStore;

  ContentController({
    required ContentRepository contentRepository,
    required MediaRepository mediaRepository,
    required MediaStore mediaStore,
  }) : _contentRepository = contentRepository,
       _mediaRepository = mediaRepository,
       _mediaStore = mediaStore;

  Future<Content?> getContentById(ContentId id) => _contentRepository.getById(id);

  /// Returns the local file of a stored media, or throws if it is unknown.
  Future<File> getMediaFile(String sha256) async {
    final media = await _mediaRepository.getBySHA256(sha256);
    if (media == null) throw StateError('Media not found: $sha256');
    return _mediaStore.fileFor(media);
  }
}
