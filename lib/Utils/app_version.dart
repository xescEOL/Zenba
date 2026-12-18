const String kAppVersion = '0.8.1';

/// Compares two semantic versions (major.minor.patch).
/// Returns a negative value if [a] is older than [b], 0 if equal,
/// and a positive value if [a] is newer than [b].
int compareAppVersions(String a, String b) {
  final pa = _parseAppVersion(a);
  final pb = _parseAppVersion(b);
  for (int i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return 0;
}

List<int> _parseAppVersion(String version) {
  final clean = version.split('+').first.split('-').first;
  final parts = clean.split('.');
  final result = List<int>.filled(3, 0);
  for (int i = 0; i < 3 && i < parts.length; i++) {
    final match = RegExp(r'^\d+').stringMatch(parts[i].trim());
    result[i] = match == null ? 0 : (int.tryParse(match) ?? 0);
  }
  return result;
}
