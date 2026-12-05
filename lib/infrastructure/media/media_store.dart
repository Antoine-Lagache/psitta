import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:psitta/application/models/content/media.dart';

/// Loads the bytes of a Flutter asset from its bundle path.
typedef AssetLoader = Future<Uint8List> Function(String path);

/// Keeps media files in a persistent directory, named by their SHA-256.
///
/// A media file is read only from this directory. A media bundled with the
/// application is copied there from its asset on first use. The store does not
/// read the database: the caller provides the media metadata.
final class MediaStore {
  static const _assetScheme = 'asset://';

  final Directory directory;
  final AssetLoader _loadAsset;

  /// Files checked or written during this run, by SHA-256.
  final _files = <String, Future<File>>{};

  MediaStore(this.directory, {required AssetLoader loadAsset}) : _loadAsset = loadAsset;

  /// Returns the local file of [media], copying it from its asset if needed.
  Future<File> fileFor(Media media) {
    return _files.putIfAbsent(media.sha256, () async {
      try {
        return await _provide(media);
      } on Object {
        // Forget the failed attempt so a later render can retry it.
        unawaited(_files.remove(media.sha256));
        rethrow;
      }
    });
  }

  Future<File> _provide(Media media) async {
    final target = File(
      '${directory.path}${Platform.pathSeparator}${media.sha256}.${_extension(media)}',
    );
    if (await target.exists() && _hash(await target.readAsBytes()) == media.sha256) {
      return target;
    }
    if (!media.path.startsWith(_assetScheme)) {
      throw StateError('Media file is missing: ${media.sha256}');
    }
    final bytes = await _loadAsset(media.path.substring(_assetScheme.length));
    if (_hash(bytes) != media.sha256) {
      throw FormatException('Bundled media checksum mismatch: ${media.sha256}');
    }
    await directory.create(recursive: true);
    final temporary = File('${target.path}.installing');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      // Windows cannot rename over an existing file, such as a damaged copy.
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
    return target;
  }

  static String _hash(List<int> bytes) => sha256.convert(bytes).toString();

  static String _extension(Media media) => switch (media.mimeType) {
    'audio/ogg' => 'ogg',
    _ => throw FormatException('Unsupported media type: ${media.mimeType}'),
  };
}
