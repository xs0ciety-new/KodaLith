import 'dart:convert';
import '../../core/languages.dart';

enum DiagLevel { error, warning }

class CodeDiagnostic {
  final int line;
  final int column;
  final String message;
  final DiagLevel level;
  final String source;

  const CodeDiagnostic({
    required this.line,
    this.column = 1,
    required this.message,
    required this.level,
    this.source = 'static',
  });

  String get label => '$line:$column ${level == DiagLevel.error ? "error" : "warn"}: $message';
}

class CodeDiagnosticsEngine {
  static const int maxBytes = 150 * 1024;

  static List<CodeDiagnostic> analyze(String code, LanguageSpec lang) {
    if (code.isEmpty || code.length > maxBytes) return const [];
    if (lang.id == 'json') {
      try {
        jsonDecode(code);
        return const [];
      } on FormatException catch (e) {
        final lc = _lineCol(code, e.offset ?? 0);
        return [CodeDiagnostic(line: lc.$1, column: lc.$2, message: e.message, level: DiagLevel.error)];
      }
    }
    if (lang.id == 'plaintext' || lang.id == 'markdown') return const [];

    final issues = <CodeDiagnostic>[];
    final stack = <(String, int, int)>[];
    const pairs = {')': '(', '}': '{', ']': '['};
    int line = 1, col = 0;
    String? quote;
    bool esc = false, lineCmt = false, blkCmt = false;

    final slashCmt = {'dart', 'cpp', 'c', 'java', 'kotlin', 'javascript', 'typescript', 'go', 'rust', 'php', 'css'}.contains(lang.id);
    final hashCmt = {'python', 'bash', 'ruby', 'yaml'}.contains(lang.id);

    for (int i = 0; i < code.length; i++) {
      final ch = code[i];
      final next = i + 1 < code.length ? code[i + 1] : '';
      if (ch == '\n') {
        line++;
        col = 0;
        lineCmt = false;
        esc = false;
        continue;
      }
      col++;
      if (lineCmt) continue;
      if (blkCmt) {
        if (ch == '*' && next == '/') {
          blkCmt = false;
          i++;
          col++;
        }
        continue;
      }
      if (quote != null) {
        if (esc) {
          esc = false;
          continue;
        }
        if (ch == '\\') {
          esc = true;
          continue;
        }
        if (ch == quote) quote = null;
        continue;
      }
      if (slashCmt && ch == '/' && next == '/') {
        lineCmt = true;
        i++;
        col++;
        continue;
      }
      if (slashCmt && ch == '/' && next == '*') {
        blkCmt = true;
        i++;
        col++;
        continue;
      }
      if (hashCmt && ch == '#') {
        lineCmt = true;
        continue;
      }
      if (ch == '"' || ch == "'") {
        if (ch == "'" && lang.id == 'rust') continue;
        quote = ch;
        continue;
      }
      if (ch == '(' || ch == '{' || ch == '[') {
        stack.add((ch, line, col));
      } else if (pairs.containsKey(ch)) {
        if (stack.isEmpty) {
          issues.add(CodeDiagnostic(line: line, column: col, message: 'Kurung "$ch" berlebih', level: DiagLevel.error));
        } else {
          final top = stack.removeLast();
          if (top.$1 != pairs[ch]) {
            issues.add(CodeDiagnostic(line: line, column: col, message: 'Harusnya menutup "${top.$1}" (baris ${top.$2})', level: DiagLevel.error));
          }
        }
      }
      if (issues.length >= 25) break;
    }

    if (quote != null && issues.length < 25) {
      issues.add(CodeDiagnostic(line: line, column: col, message: 'Kutipan $quote belum ditutup', level: DiagLevel.error));
    }
    if (blkCmt && issues.length < 25) {
      issues.add(CodeDiagnostic(line: line, column: col, message: 'Komentar /* belum ditutup', level: DiagLevel.warning));
    }
    for (final s in stack) {
      if (issues.length >= 25) break;
      issues.add(CodeDiagnostic(line: s.$2, column: s.$3, message: 'Kurung "${s.$1}" belum ditutup', level: DiagLevel.error));
    }
    return issues;
  }

  static List<CodeDiagnostic> parseStderr(String stderrLine) {
    final t = stderrLine.trim();
    if (t.isEmpty) return const [];
    final m1 = RegExp(r'^.+?:(\d+)(?::(\d+))?:\s*(error|warning|fatal error):\s*(.+)$', caseSensitive: false).firstMatch(t);
    if (m1 != null) {
      return [
        CodeDiagnostic(
          line: int.tryParse(m1.group(1)!) ?? 1,
          column: int.tryParse(m1.group(2) ?? '1') ?? 1,
          message: m1.group(4)!.trim(),
          level: m1.group(3)!.toLowerCase().contains('warn') ? DiagLevel.warning : DiagLevel.error,
          source: 'compiler',
        ),
      ];
    }
    final m2 = RegExp(r'File\s+"[^"]+",\s+line\s+(\d+)', caseSensitive: false).firstMatch(t);
    if (m2 != null) {
      return [CodeDiagnostic(line: int.tryParse(m2.group(1)!) ?? 1, message: t, level: DiagLevel.error, source: 'compiler')];
    }
    return const [];
  }

  static (int, int) _lineCol(String s, int offset) {
    int l = 1, c = 1;
    final lim = offset.clamp(0, s.length);
    for (int i = 0; i < lim; i++) {
      if (s[i] == '\n') {
        l++;
        c = 1;
      } else {
        c++;
      }
    }
    return (l, c);
  }
}
