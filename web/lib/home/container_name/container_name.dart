/// Names the server accepts for a container: it checks the same pattern.
final _namePattern = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,62}$');

/// Whether [name] is a valid container name.
bool isValidContainerName(String name) => _namePattern.hasMatch(name);

/// The name the server gives a clone of [source] by default:
/// `<source>-copy`, then `<source>-copy-2` and so on, skipping the [taken]
/// names. [source] is shortened when needed to keep the name within 63
/// characters.
String defaultCloneName(String source, Set<String> taken) {
  for (var i = 1; ; i++) {
    final suffix = i == 1 ? '-copy' : '-copy-$i';
    final maxLength = 63 - suffix.length;
    final base = source.length > maxLength
        ? source.substring(0, maxLength)
        : source;
    final name = '$base$suffix';
    if (!taken.contains(name)) return name;
  }
}
