import 'package:html/parser.dart' as html_parser;

/// The only supported internal HTML media URI scheme in a bank.
String? mediaHashFromUri(String? value) {
  const prefix = 'psitta://media/';
  if (value == null) return null;
  if (value.startsWith('media://')) {
    throw const FormatException('Legacy HTML media URI must be migrated');
  }
  if (!value.startsWith(prefix)) return null;
  final hash = value.substring(prefix.length);
  if (!RegExp(r'^[0-9a-fA-F]{64}/// Uses the same supported attributes as the HTML renderer.
Set<String> mediaHashesInHtml(String html) {
  final fragment = html_parser.parseFragment(html);
  return {
    for (final element in fragment.querySelectorAll('[src], [poster]'))
      for (final attribute in ['src', 'poster'])
        if (mediaHashFromUri(element.attributes[attribute]) case final String hash) hash,
  };
}
).hasMatch(hash)) {
    throw const FormatException('HTML media reference must contain a SHA-256');
  }
  return hash;
}

/// Uses the same supported attributes as the HTML renderer.
Set<String> mediaHashesInHtml(String html) {
  final fragment = html_parser.parseFragment(html);
  return {
    for (final element in fragment.querySelectorAll('[src], [poster]'))
      for (final attribute in ['src', 'poster'])
        if (mediaHashFromUri(element.attributes[attribute]) case final String hash) hash,
  };
}
