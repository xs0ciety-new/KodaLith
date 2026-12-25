import 'dart:convert';
import 'package:http/http.dart' as http;

class CloudRunResult {
  final int exitCode;
  final String compiler;
  final String stdout;
  final String stderr;
  final String compilerOutput;

  const CloudRunResult({
    required this.exitCode,
    required this.compiler,
    required this.stdout,
    required this.stderr,
    this.compilerOutput = '',
  });
}

/// Zero-setup cloud compiler client backed by Wandbox (https://wandbox.org).
/// Dynamically resolves the latest available compiler per language from
/// /api/list.json and caches it in memory so version upgrades don't break runs.
class WandboxRunner {
  static const String _listUrl = 'https://wandbox.org/api/list.json';
  static const String _compileUrl = 'https://wandbox.org/api/compile.json';

  static List<Map<String, dynamic>>? _cachedList;

  /// Maps our internal language IDs to Wandbox "language" field values.
  static const Map<String, List<String>> _langAliases = {
    'python': ['Python'],
    'javascript': ['JavaScript'],
    'typescript': ['TypeScript'],
    'cpp': ['C++'],
    'c': ['C'],
    'java': ['Java'],
    'go': ['Go'],
    'rust': ['Rust'],
    'php': ['PHP'],
    'ruby': ['Ruby'],
    'lua': ['Lua'],
    'perl': ['Perl'],
    'swift': ['Swift'],
    'csharp': ['C#'],
    'bash': ['Bash script'],
    'sql': ['SQL'],
    'dart': ['Dart'],
    'kotlin': ['Kotlin'],
  };

  /// Preferred compiler name prefixes per language so we pick the right runtime
  /// (e.g. CPython 3 over Python 2, Node.js over SpiderMonkey, GCC over obscure forks).
  static const Map<String, List<String>> _preferredPrefixes = {
    'python': ['cpython-3', 'cpython-head', 'cpython'],
    'javascript': ['nodejs-', 'nodejs'],
    'typescript': ['typescript-'],
    'cpp': ['gcc-head', 'gcc-'],
    'c': ['gcc-head-c', 'gcc-'],
    'java': ['openjdk-jdk', 'openjdk-'],
    'go': ['go-'],
    'rust': ['rust-'],
    'php': ['php-'],
    'ruby': ['ruby-'],
    'lua': ['lua-'],
    'perl': ['perl-'],
    'swift': ['swift-'],
    'csharp': ['mono-'],
    'bash': ['bash'],
    'sql': ['sqlite-'],
  };

  static const Set<String> supportedIds = {
    'python',
    'javascript',
    'typescript',
    'cpp',
    'c',
    'java',
    'go',
    'rust',
    'php',
    'ruby',
    'lua',
    'perl',
    'swift',
    'csharp',
    'bash',
    'sql',
    'dart',
    'kotlin',
  };

  static String? langIdFromCommand(String cmd) {
    switch (cmd.toLowerCase()) {
      case 'python':
      case 'python3':
      case 'py':
        return 'python';
      case 'node':
      case 'nodejs':
      case 'js':
        return 'javascript';
      case 'ts':
      case 'tsx':
      case 'tsc':
        return 'typescript';
      case 'g++':
      case 'clang++':
      case 'c++':
        return 'cpp';
      case 'gcc':
      case 'clang':
      case 'cc':
        return 'c';
      case 'java':
      case 'javac':
        return 'java';
      case 'go':
        return 'go';
      case 'rustc':
      case 'rust':
        return 'rust';
      case 'php':
        return 'php';
      case 'ruby':
      case 'rb':
        return 'ruby';
      case 'lua':
        return 'lua';
      case 'perl':
        return 'perl';
      case 'swift':
        return 'swift';
      case 'mcs':
      case 'csc':
      case 'csharp':
      case 'dotnet':
        return 'csharp';
      case 'bash':
      case 'sh':
        return 'bash';
      case 'sqlite3':
      case 'sqlite':
      case 'sql':
        return 'sql';
      case 'dart':
        return 'dart';
      case 'kotlinc':
      case 'kotlin':
        return 'kotlin';
      default:
        return null;
    }
  }

  Future<List<Map<String, dynamic>>> _loadCompilers() async {
    if (_cachedList != null && _cachedList!.isNotEmpty) return _cachedList!;
    final res = await http
        .get(Uri.parse(_listUrl))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('Gagal mengambil daftar compiler (HTTP ${res.statusCode})');
    }
    final decoded = jsonDecode(res.body) as List<dynamic>;
    _cachedList = decoded
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    return _cachedList!;
  }

  Future<String?> resolveCompiler(String langId) async {
    final aliases = _langAliases[langId];
    if (aliases == null) return null;

    final list = await _loadCompilers();
    final candidates = list.where((entry) {
      final entryLang = (entry['language'] ?? '').toString();
      return aliases.any((a) => entryLang.toLowerCase() == a.toLowerCase());
    }).toList();

    if (candidates.isEmpty) return null;

    final prefs = _preferredPrefixes[langId] ?? const [];
    for (final prefix in prefs) {
      final matched = candidates.where((c) {
        final name = (c['name'] ?? '').toString().toLowerCase();
        return name.startsWith(prefix.toLowerCase());
      }).toList();
      if (matched.isNotEmpty) {
        // Prefer head/newest version among matches
        matched.sort((a, b) {
          final na = (a['name'] ?? '').toString();
          final nb = (b['name'] ?? '').toString();
          final ha = na.contains('head') ? 1 : 0;
          final hb = nb.contains('head') ? 1 : 0;
          if (ha != hb) return hb.compareTo(ha);
          return nb.compareTo(na);
        });
        return matched.first['name']?.toString();
      }
    }

    return candidates.first['name']?.toString();
  }

  Future<CloudRunResult> execute({
    required String langId,
    required String code,
    String stdin = '',
    List<Map<String, String>> extraFiles = const [],
  }) async {
    final compiler = await resolveCompiler(langId);
    if (compiler == null) {
      return CloudRunResult(
        exitCode: 127,
        compiler: 'none',
        stdout: '',
        stderr:
            'Bahasa "$langId" belum tersedia di Cloud Runner (Wandbox). '
            'Pakai mode Remote Server (server/kodalith_server.py) untuk menjalankan bahasa ini.',
      );
    }

    final payload = <String, dynamic>{
      'compiler': compiler,
      'code': code,
      'stdin': stdin,
    };
    if (extraFiles.isNotEmpty) {
      payload['codes'] = extraFiles;
    }

    final res = await http
        .post(
          Uri.parse(_compileUrl),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 40));

    if (res.statusCode != 200) {
      return CloudRunResult(
        exitCode: 1,
        compiler: compiler,
        stdout: '',
        stderr: 'Cloud Runner error HTTP ${res.statusCode}: ${res.body}',
      );
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final statusStr = (data['status'] ?? '0').toString();
    final exitCode = int.tryParse(statusStr) ?? 1;
    final compilerOut = (data['compiler_output'] ?? '').toString();
    final compilerErr = (data['compiler_error'] ?? '').toString();
    final programOut = (data['program_output'] ?? '').toString();
    final programErr = (data['program_error'] ?? '').toString();

    final combinedErr = [
      if (compilerErr.trim().isNotEmpty) compilerErr.trimRight(),
      if (programErr.trim().isNotEmpty) programErr.trimRight(),
    ].join('\n');

    return CloudRunResult(
      exitCode: exitCode,
      compiler: compiler,
      stdout: programOut,
      stderr: combinedErr,
      compilerOutput: compilerOut,
    );
  }
}
