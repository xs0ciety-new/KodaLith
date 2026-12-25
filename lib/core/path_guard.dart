import 'package:path/path.dart' as p;

class PathGuard {
  static bool isSafeRelative(String relPath) {
    final s = relPath.trim().replaceAll('\\', '/');
    if (s.isEmpty || s.startsWith('/') || s.contains('\u0000')) return false;
    final norm = p.posix.normalize(s);
    if (norm.startsWith('..') || norm.contains('/../')) return false;
    return true;
  }

  static String resolveSafe(String root, String relPath) {
    if (!isSafeRelative(relPath)) {
      throw ArgumentError('Path tidak valid: $relPath');
    }
    final base = p.canonicalize(root);
    final out = p.canonicalize(p.join(base, relPath));
    if (!p.isWithin(base, out) && out != base) {
      throw ArgumentError('Path di luar workspace: $relPath');
    }
    return out;
  }
}
