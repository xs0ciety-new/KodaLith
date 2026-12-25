import 'package:flutter/material.dart';
import '../../core/languages.dart';
import '../../core/theme/ide_theme.dart';

/// Multi-theme syntax highlighter modeled after VS Code Dark+, One Dark Pro,
/// and Tokyo Night. Runs in a single pass with zero external dependencies.
class SyntaxHighlightingController extends TextEditingController {
  LanguageSpec lang;
  EditorSyntaxTheme theme;

  SyntaxHighlightingController({
    super.text,
    required this.lang,
    this.theme = EditorSyntaxTheme.vsCodeDark,
  });

  static const int _maxHighlightBytes = 300 * 1024;

  static const Set<String> _controlKeywords = {
    'if', 'else', 'elif', 'for', 'while', 'do', 'switch', 'case', 'default',
    'break', 'continue', 'return', 'try', 'catch', 'except', 'finally', 'throw',
    'raise', 'yield', 'await', 'async', 'import', 'export', 'from', 'as', 'in',
    'is', 'not', 'and', 'or', 'pass', 'with', 'lambda', 'include', 'using',
    'match', 'defer', 'go', 'select', 'when',
  };

  static const Set<String> _declKeywords = {
    'def', 'class', 'struct', 'enum', 'interface', 'extends', 'implements',
    'function', 'fn', 'func', 'fun', 'var', 'let', 'const', 'final', 'val',
    'static', 'public', 'private', 'protected', 'override', 'abstract', 'new',
    'this', 'self', 'super', 'void', 'int', 'long', 'short', 'float', 'double',
    'bool', 'boolean', 'char', 'byte', 'auto', 'true', 'false', 'True', 'False',
    'null', 'nullptr', 'None', 'undefined', 'namespace', 'package', 'typedef',
    'template', 'typename', 'virtual', 'explicit', 'inline', 'extern', 'mut',
    'pub', 'impl', 'trait', 'where', 'module', 'end', 'then', 'local', 'global',
    'echo', 'SELECT', 'FROM', 'WHERE', 'INSERT', 'INTO', 'VALUES', 'UPDATE',
    'SET', 'DELETE', 'CREATE', 'TABLE', 'DROP', 'JOIN', 'ON', 'ORDER', 'BY',
    'GROUP', 'LIMIT', 'AS', 'AND', 'OR', 'NOT', 'NULL', 'PRIMARY', 'KEY',
  };

  static const Set<String> _builtins = {
    'print', 'println', 'printf', 'cout', 'cin', 'endl', 'std', 'console',
    'document', 'window', 'alert', 'String', 'List', 'Map', 'Set', 'Object',
    'Array', 'Promise', 'Future', 'Widget', 'State', 'BuildContext', 'Color',
    'Text', 'Container', 'Column', 'Row', 'Scaffold', 'Center', 'Padding',
    'Math', 'JSON', 'Date', 'RegExp', 'Error', 'Exception', 'len', 'range',
    'str', 'dict', 'list', 'tuple', 'set', 'main', 'fmt', 'System', 'out',
    'vector', 'string', 'map', 'iostream', 'fetch', 'require', 'module',
  };

  static final RegExp _markupTokenRe = RegExp(
    r'<!--[\s\S]*?-->'
    r'|<!DOCTYPE[^>]*>'
    r'|</?[A-Za-z][A-Za-z0-9:-]*'
    r'|/?>'
    r'|\b[A-Za-z_:][A-Za-z0-9_.:-]*(?=\s*=)'
    r'|"[^"]*"'
    r"|'[^']*'",
  );

  static final RegExp _cssTokenRe = RegExp(
    r'/\*[\s\S]*?\*/'
    r'|"[^"]*"'
    r"|'[^']*'"
    r'|#[0-9A-Fa-f]{3,8}\b'
    r'|@[A-Za-z-]+'
    r'|[A-Za-z-]+(?=\s*:)'
    r'|\b\d+(?:\.\d+)?(?:px|em|rem|%|vh|vw|s|ms|deg)?\b'
    r'|[.#][A-Za-z_][A-Za-z0-9_-]*',
  );

  static final RegExp _jsonTokenRe = RegExp(
    r'"(?:\\.|[^"\\])*"(?=\s*:)'
    r'|"(?:\\.|[^"\\])*"'
    r'|\b(?:true|false|null)\b'
    r'|-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b',
  );

  static final RegExp _codeTokenRe = RegExp(
    r'"""[\s\S]*?"""'
    r"|'''[\s\S]*?'''"
    r'|//[^\n]*'
    r'|/\*[\s\S]*?\*/'
    r'|#[ \t]*(?:include|define|ifdef|ifndef|endif|pragma)\b[^\n]*'
    r'|#[^\n]*'
    r'|--[^\n]*'
    r'|"(?:\\.|[^"\\])*"'
    r"|'(?:\\.|[^'\\])*'"
    r'|`(?:\\.|[^`\\])*`'
    r'|@[A-Za-z_][A-Za-z0-9_]*'
    r'|\b0[xX][0-9A-Fa-f]+\b'
    r'|\b\d+(?:\.\d+)?\b'
    r'|\b[A-Za-z_][A-Za-z0-9_]*(?=\s*\()'
    r'|\b[A-Za-z_][A-Za-z0-9_]*\b',
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final source = text;
    if (source.isEmpty ||
        source.length > _maxHighlightBytes ||
        lang.id == 'plaintext' ||
        lang.id == 'markdown') {
      return TextSpan(style: style, text: source);
    }

    final isMarkup = lang.id == 'html' || lang.id == 'xml';
    final isCss = lang.id == 'css';
    final isJson = lang.id == 'json';
    final re = isMarkup
        ? _markupTokenRe
        : (isCss ? _cssTokenRe : (isJson ? _jsonTokenRe : _codeTokenRe));

    final children = <TextSpan>[];
    var cursor = 0;

    for (final match in re.allMatches(source)) {
      if (match.start > cursor) {
        children.add(TextSpan(text: source.substring(cursor, match.start)));
      }
      final tok = match.group(0)!;
      final tokColor = isMarkup
          ? _colorForMarkup(tok)
          : (isCss
              ? _colorForCss(tok)
              : (isJson
                  ? _colorForJson(tok, source, match.end)
                  : _colorForCode(tok, source, match.end)));

      if (tokColor != null) {
        children.add(
          TextSpan(
            text: tok,
            style: TextStyle(
              color: tokColor,
              fontStyle: tokColor == theme.comment ? FontStyle.italic : FontStyle.normal,
            ),
          ),
        );
      } else {
        children.add(TextSpan(text: tok));
      }
      cursor = match.end;
    }

    if (cursor < source.length) {
      children.add(TextSpan(text: source.substring(cursor)));
    }

    return TextSpan(style: style, children: children);
  }

  Color? _colorForMarkup(String tok) {
    if (tok.startsWith('<!--')) return theme.comment;
    if (tok.startsWith('<!')) return theme.punct;
    if (tok.startsWith('</') || tok.startsWith('<')) return theme.tag;
    if (tok == '>' || tok == '/>') return theme.punct;
    if (tok.startsWith('"') || tok.startsWith("'")) return theme.string;
    return theme.attr;
  }

  Color? _colorForCss(String tok) {
    if (tok.startsWith('/*')) return theme.comment;
    if (tok.startsWith('"') || tok.startsWith("'")) return theme.string;
    if (tok.startsWith('@')) return theme.control;
    if (tok.startsWith('#') && RegExp(r'^#[0-9A-Fa-f]{3,8}$').hasMatch(tok)) {
      return theme.number;
    }
    if (tok.startsWith('.') || tok.startsWith('#')) return theme.function;
    if (RegExp(r'^\d').hasMatch(tok)) return theme.number;
    return theme.attr;
  }

  Color? _colorForJson(String tok, String source, int end) {
    if (tok.startsWith('"')) {
      var idx = end;
      while (idx < source.length && (source[idx] == ' ' || source[idx] == '\t')) {
        idx++;
      }
      return (idx < source.length && source[idx] == ':') ? theme.attr : theme.string;
    }
    if (tok == 'true' || tok == 'false' || tok == 'null') return theme.keyword;
    return theme.number;
  }

  Color? _colorForCode(String tok, String source, int end) {
    if (tok.startsWith('//') || tok.startsWith('/*')) return theme.comment;
    if (tok.startsWith('--') && lang.id == 'sql') return theme.comment;
    if (tok.startsWith('#')) {
      if (lang.id == 'cpp' || lang.id == 'c') return theme.control;
      if (lang.id == 'python' ||
          lang.id == 'bash' ||
          lang.id == 'ruby' ||
          lang.id == 'perl' ||
          lang.id == 'yaml') {
        return theme.comment;
      }
      return null;
    }
    if (tok.startsWith('"') || tok.startsWith("'") || tok.startsWith('`')) {
      return theme.string;
    }
    if (tok.startsWith('@')) return theme.control;
    if (RegExp(r'^\d').hasMatch(tok)) return theme.number;
    if (_controlKeywords.contains(tok)) return theme.control;
    if (_declKeywords.contains(tok)) return theme.keyword;
    if (_builtins.contains(tok)) return theme.type;

    var idx = end;
    while (idx < source.length && (source[idx] == ' ' || source[idx] == '\t')) {
      idx++;
    }
    if (idx < source.length && source[idx] == '(') return theme.function;

    if (tok.length >= 2 &&
        tok[0].toUpperCase() == tok[0] &&
        tok[0].toLowerCase() != tok[0]) {
      return theme.type;
    }
    return null;
  }
}
