import 'package:psitta/utils/media_reference.dart';
import 'package:test/test.dart';

void main() {
  final hash = List.filled(64, 'a').join();

  test('only canonical media URIs are supported', () {
    expect(mediaHashFromUri('psitta://media/$hash'), hash);
    expect(mediaHashFromUri('https://example.com/file.ogg'), isNull);
    expect(mediaHashFromUri('psitta://other/$hash'), isNull);
    expect(mediaHashFromUri(null), isNull);
    expect(() => mediaHashFromUri('media://$hash'), throwsFormatException);
    expect(() => mediaHashFromUri('psitta://media/bad'), throwsFormatException);
  });

  test('extracts canonical src and poster references without duplicates', () {
    expect(
      mediaHashesInHtml(
        '<video src="psitta://media/$hash" poster="psitta://media/$hash">'
        '</video><p>media://$hash</p>',
      ),
      {hash},
    );
  });
}
