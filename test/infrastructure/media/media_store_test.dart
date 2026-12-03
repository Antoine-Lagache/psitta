import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:psitta/application/models/content/media.dart';
import 'package:psitta/infrastructure/media/media_store.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late Directory directory;
  late List<String> loads;
  final bytes = Uint8List.fromList('audio'.codeUnits);
  final hash = sha256.convert(bytes).toString();

  Media media({String path = 'asset://assets/audio/a.ogg', String? sha}) => Media(
    id: 1,
    path: path,
    mimeType: 'audio/ogg',
    size: bytes.length,
    sha256: sha ?? hash,
  );

  MediaStore store({Uint8List? asset}) => MediaStore(
    directory,
    loadAsset: (path) async {
      loads.add(path);
      return asset ?? bytes;
    },
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('psitta-media-store-');
    directory = Directory('${root.path}/media');
    loads = [];
  });
  tearDown(() => root.delete(recursive: true));

  test('copies a bundled media from its asset into the directory', () async {
    final file = await store().fileFor(media());

    expect(file.path, '${directory.path}${Platform.pathSeparator}$hash.ogg');
    expect(await file.readAsBytes(), bytes);
    expect(loads, ['assets/audio/a.ogg']);
    expect(directory.listSync(), hasLength(1));
  });

  test('reuses a valid file, even after a restart', () async {
    await store().fileFor(media());
    final restarted = store();

    await restarted.fileFor(media());
    await restarted.fileFor(media());

    expect(loads, hasLength(1));
  });

  test('replaces a damaged file with the asset', () async {
    await directory.create(recursive: true);
    await File('${directory.path}/$hash.ogg').writeAsString('damaged');

    final file = await store().fileFor(media());

    expect(await file.readAsBytes(), bytes);
    expect(loads, hasLength(1));
  });

  test('rejects an asset whose content does not match its hash', () async {
    final mediaStore = store(asset: Uint8List.fromList('other'.codeUnits));

    await expectLater(mediaStore.fileFor(media()), throwsFormatException);
    expect(directory.existsSync() ? directory.listSync() : [], isEmpty);

    // A failed attempt is not kept: the next call tries again.
    await expectLater(mediaStore.fileFor(media()), throwsFormatException);
    expect(loads, hasLength(2));
  });

  test('fails when a media without asset has no file', () async {
    await expectLater(store().fileFor(media(path: 'user/a.ogg')), throwsStateError);
    expect(loads, isEmpty);
  });

  test('copies a media once for simultaneous requests', () async {
    final mediaStore = store();

    final files = await Future.wait([
      mediaStore.fileFor(media()),
      mediaStore.fileFor(media()),
    ]);

    expect(files.first.path, files.last.path);
    expect(loads, hasLength(1));
  });
}
