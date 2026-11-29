import 'package:html/parser.dart' as html_parser;

/// Internal HTML media links. Both spellings exist in historical content.
String? mediaHashFromUri(String? value) {
  if (value == null) return null;
  for (final prefix in ['media://', 'psitta://media/']) {
    if (!value.startsWith(prefix)) continue;
    final hash = value.substring(prefix.length);
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hash)) {
      throw const FormatException('HTML media reference must contain a SHA-256');
    }
    return hash;
  }
  return null;
}

/// Uses the same supported attributes as the HTML renderer.
Set<String> mediaHashesInHtml(String html) {
  final fragment = html_parser.parseFragment(html);
  return {
    for (final element in fragment.querySelectorAll('[src], [poster]'))
      for (final attribute in ['src', 'poster'])
        if (mediaHashFromUri(element.attributes[attribute]) case final String hash)
          hash,
  };
}
