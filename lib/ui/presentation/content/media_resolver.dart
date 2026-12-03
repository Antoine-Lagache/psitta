import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:psitta/utils/media_reference.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:psitta/application/controllers/content_controller.dart';
import 'package:path_provider/path_provider.dart';

/// Rewrites internal `psitta://media/` references to local file URIs in HTML.
class MediaResolver {
  static final Map<String, Future<String>> _assetFiles = {};
  final ContentController _contentController;

  MediaResolver(this._contentController);

  /// Resolves supported media-bearing attributes in [html].
  Future<String> resolve(String html) async {
    final fragment = html_parser.parseFragment(html);

    // Only simple URI-valued attributes are supported for now.
    // URI-list attributes such as `srcset` are intentionally not handled.
    final elements = fragment.querySelectorAll('[src], [poster]');

    for (final element in elements) {
      await _resolveAttribute(element, 'src');
      await _resolveAttribute(element, 'poster');
    }

    return fragment.outerHtml;
  }

  Future<void> _resolveAttribute(Element element, String attribute) async {
    final sha256 = mediaHashFromUri(element.attributes[attribute]);
    if (sha256 == null) return;

    final media = await _contentController.getMediaBySHA256(sha256);

    if (media == null) {
      throw StateError('Media not found: $sha256');
    }

    final path = media.path.startsWith('asset://')
        ? await _materializeAsset(media.path, sha256)
        : media.path;
    element.attributes[attribute] = Uri.file(path).toString();
  }

  Future<String> _materializeAsset(String uri, String expectedSha256) {
    return _assetFiles.putIfAbsent(uri, () async {
      try {
        return await _writeAssetFile(uri, expectedSha256);
      } on Object {
        // Forget the failed attempt so a later render can retry it.
        unawaited(_assetFiles.remove(uri));
        rethrow;
      }
    });
  }

  Future<String> _writeAssetFile(String uri, String expectedSha256) async {
    final assetPath = uri.substring('asset://'.length);
    final data = await rootBundle.load(assetPath);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    if (sha256.convert(bytes).toString() != expectedSha256) {
      throw FormatException('Bundled media checksum mismatch: $expectedSha256');
    }
    final temporaryDirectory = await getTemporaryDirectory();
    final directory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}psitta-media',
    );
    await directory.create(recursive: true);
    final target = File('${directory.path}${Platform.pathSeparator}$expectedSha256.ogg');
    if (await target.exists()) {
      final current = await target.readAsBytes();
      if (sha256.convert(current).toString() == expectedSha256) return target.path;
    }
    final temporary = File('${target.path}.installing');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
    return target.path;
  }
}
