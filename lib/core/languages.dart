import 'package:flutter/material.dart';

class LanguageSpec {
  final String id;
  final String name;
  final String extTag;
  final List<String> extensions;
  final String? runCommand;
  final Color color;

  const LanguageSpec({
    required this.id,
    required this.name,
    required this.extTag,
    required this.extensions,
    this.runCommand,
    required this.color,
  });

  bool get hasRunner => runCommand != null;
  bool get isHtml => id == 'html';

  static const List<LanguageSpec> all = [
    LanguageSpec(id: 'cpp', name: 'C++', extTag: 'C++', extensions: ['.cpp', '.cc', '.cxx', '.hpp', '.h'], runCommand: 'g++ {file}', color: Color(0xFF60A5FA)),
    LanguageSpec(id: 'c', name: 'C', extTag: 'C', extensions: ['.c'], runCommand: 'gcc {file}', color: Color(0xFF93C5FD)),
    LanguageSpec(id: 'python', name: 'Python', extTag: 'PY', extensions: ['.py'], runCommand: 'python {file}', color: Color(0xFFFACC15)),
    LanguageSpec(id: 'javascript', name: 'JavaScript', extTag: 'JS', extensions: ['.js', '.mjs', '.cjs'], runCommand: 'node {file}', color: Color(0xFFFDE047)),
    LanguageSpec(id: 'typescript', name: 'TypeScript', extTag: 'TS', extensions: ['.ts', '.tsx'], runCommand: 'ts {file}', color: Color(0xFF3B82F6)),
    LanguageSpec(id: 'html', name: 'HTML', extTag: 'HTM', extensions: ['.html', '.htm'], runCommand: 'preview {file}', color: Color(0xFFF97316)),
    LanguageSpec(id: 'java', name: 'Java', extTag: 'JV', extensions: ['.java'], runCommand: 'java {file}', color: Color(0xFFFB923C)),
    LanguageSpec(id: 'go', name: 'Go', extTag: 'GO', extensions: ['.go'], runCommand: 'go run {file}', color: Color(0xFF2DD4BF)),
    LanguageSpec(id: 'rust', name: 'Rust', extTag: 'RS', extensions: ['.rs'], runCommand: 'rustc {file}', color: Color(0xFFF97316)),
    LanguageSpec(id: 'php', name: 'PHP', extTag: 'PHP', extensions: ['.php'], runCommand: 'php {file}', color: Color(0xFF818CF8)),
    LanguageSpec(id: 'ruby', name: 'Ruby', extTag: 'RB', extensions: ['.rb'], runCommand: 'ruby {file}', color: Color(0xFFEF4444)),
    LanguageSpec(id: 'lua', name: 'Lua', extTag: 'LUA', extensions: ['.lua'], runCommand: 'lua {file}', color: Color(0xFF60A5FA)),
    LanguageSpec(id: 'perl', name: 'Perl', extTag: 'PL', extensions: ['.pl'], runCommand: 'perl {file}', color: Color(0xFF38BDF8)),
    LanguageSpec(id: 'swift', name: 'Swift', extTag: 'SWF', extensions: ['.swift'], runCommand: 'swift {file}', color: Color(0xFFFB923C)),
    LanguageSpec(id: 'csharp', name: 'C#', extTag: 'C#', extensions: ['.cs'], runCommand: 'mcs {file}', color: Color(0xFFA78BFA)),
    LanguageSpec(id: 'bash', name: 'Shell', extTag: 'SH', extensions: ['.sh', '.bash'], runCommand: 'bash {file}', color: Color(0xFF22C55E)),
    LanguageSpec(id: 'sql', name: 'SQL', extTag: 'SQL', extensions: ['.sql'], runCommand: 'sqlite3 {file}', color: Color(0xFFCBD5E1)),
    LanguageSpec(id: 'dart', name: 'Dart', extTag: 'DRT', extensions: ['.dart'], runCommand: 'dart run {file}', color: Color(0xFF22D3EE)),
    LanguageSpec(id: 'kotlin', name: 'Kotlin', extTag: 'KT', extensions: ['.kt', '.kts'], runCommand: 'kotlinc {file}', color: Color(0xFFA78BFA)),
    LanguageSpec(id: 'css', name: 'CSS', extTag: 'CSS', extensions: ['.css', '.scss'], color: Color(0xFF38BDF8)),
    LanguageSpec(id: 'json', name: 'JSON', extTag: 'JSN', extensions: ['.json'], color: Color(0xFF94A3B8)),
    LanguageSpec(id: 'yaml', name: 'YAML', extTag: 'YML', extensions: ['.yaml', '.yml'], color: Color(0xFFF472B6)),
    LanguageSpec(id: 'xml', name: 'XML', extTag: 'XML', extensions: ['.xml'], color: Color(0xFFFB923C)),
    LanguageSpec(id: 'markdown', name: 'Markdown', extTag: 'MD', extensions: ['.md'], color: Color(0xFFE2E8F0)),
    LanguageSpec(id: 'plaintext', name: 'Text', extTag: 'TXT', extensions: ['.txt'], color: Color(0xFF64748B)),
  ];

  static LanguageSpec detect(String filename) {
    final lower = filename.toLowerCase();
    for (final lang in all) {
      if (lang.extensions.any((e) => lower.endsWith(e))) return lang;
    }
    return all.last;
  }
}
