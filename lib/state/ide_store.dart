import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/languages.dart';
import '../core/path_guard.dart';
import '../features/ai/ai_assistant_service.dart';
import '../features/diagnostics/code_diagnostics.dart';
import '../features/runner/wandbox_runner.dart';
import '../features/terminal/local_shell_engine.dart';

class WorkspaceFile {
  final String path;
  String content;
  bool dirty;
  WorkspaceFile({required this.path, required this.content, this.dirty = false});
  String get name => p.basename(path);
  LanguageSpec get lang => LanguageSpec.detect(name);
}

class TermLine {
  final String text;
  final String kind; // out, err, sys, warn, dim, ok
  const TermLine(this.text, this.kind);
}

class IdeState {
  final String rootDir;
  final String cwd;
  final List<WorkspaceFile> files;
  final List<String> tabs;
  final String? activePath;
  final bool wordWrap;
  final double fontSize;
  final String editorThemeId;
  final bool useCloudRunner;
  final bool useRemote;
  final String remoteUrl;
  final bool busy;
  final List<TermLine> term;
  final List<String> history;
  final List<CodeDiagnostic> diagnostics;
  final List<String> lastRunErrors;
  final int? lastRunExitCode;
  final List<AiChatMessage> aiMessages;
  final String aiProviderId;
  final String aiModel;
  final String aiBaseUrl;
  final String? previewPath;
  final int previewSeq;

  const IdeState({
    this.rootDir = '',
    this.cwd = '',
    this.files = const [],
    this.tabs = const [],
    this.activePath,
    this.wordWrap = false,
    this.fontSize = 13,
    this.editorThemeId = 'vscode',
    this.useCloudRunner = true,
    this.useRemote = false,
    this.remoteUrl = 'http://192.168.1.10:8787',
    this.busy = false,
    this.term = const [],
    this.history = const [],
    this.diagnostics = const [],
    this.lastRunErrors = const [],
    this.lastRunExitCode,
    this.aiMessages = const [],
    this.aiProviderId = 'gemini',
    this.aiModel = 'gemini-2.0-flash',
    this.aiBaseUrl = 'https://generativelanguage.googleapis.com/v1beta',
    this.previewPath,
    this.previewSeq = 0,
  });

  WorkspaceFile? get activeFile {
    if (activePath == null) return null;
    for (final f in files) {
      if (f.path == activePath) return f;
    }
    return null;
  }

  IdeState copyWith({
    String? rootDir,
    String? cwd,
    List<WorkspaceFile>? files,
    List<String>? tabs,
    String? activePath,
    bool? wordWrap,
    double? fontSize,
    String? editorThemeId,
    bool? useCloudRunner,
    bool? useRemote,
    String? remoteUrl,
    bool? busy,
    List<TermLine>? term,
    List<String>? history,
    List<CodeDiagnostic>? diagnostics,
    List<String>? lastRunErrors,
    int? lastRunExitCode,
    List<AiChatMessage>? aiMessages,
    String? aiProviderId,
    String? aiModel,
    String? aiBaseUrl,
    String? previewPath,
    int? previewSeq,
  }) {
    return IdeState(
      rootDir: rootDir ?? this.rootDir,
      cwd: cwd ?? this.cwd,
      files: files ?? this.files,
      tabs: tabs ?? this.tabs,
      activePath: activePath ?? this.activePath,
      wordWrap: wordWrap ?? this.wordWrap,
      fontSize: fontSize ?? this.fontSize,
      editorThemeId: editorThemeId ?? this.editorThemeId,
      useCloudRunner: useCloudRunner ?? this.useCloudRunner,
      useRemote: useRemote ?? this.useRemote,
      remoteUrl: remoteUrl ?? this.remoteUrl,
      busy: busy ?? this.busy,
      term: term ?? this.term,
      history: history ?? this.history,
      diagnostics: diagnostics ?? this.diagnostics,
      lastRunErrors: lastRunErrors ?? this.lastRunErrors,
      lastRunExitCode: lastRunExitCode ?? this.lastRunExitCode,
      aiMessages: aiMessages ?? this.aiMessages,
      aiProviderId: aiProviderId ?? this.aiProviderId,
      aiModel: aiModel ?? this.aiModel,
      aiBaseUrl: aiBaseUrl ?? this.aiBaseUrl,
      previewPath: previewPath ?? this.previewPath,
      previewSeq: previewSeq ?? this.previewSeq,
    );
  }
}

class IdeController extends StateNotifier<IdeState> {
  final LocalShellEngine _shell = LocalShellEngine();
  final WandboxRunner _cloudRunner = WandboxRunner();
  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  Timer? _debounce;

  IdeController() : super(const IdeState());

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final aiId = prefs.getString('ai_provider_id') ?? 'gemini';
    final preset = AiProviderPreset.byId(aiId);

    String root = '';
    if (!kIsWeb) {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'KodaLithWorkspace'));
      if (!await dir.exists()) await dir.create(recursive: true);
      root = dir.path;
    }

    state = state.copyWith(
      rootDir: root,
      cwd: root,
      fontSize: prefs.getDouble('font_size') ?? 13,
      editorThemeId: prefs.getString('editor_theme_id') ?? 'vscode',
      useCloudRunner: prefs.getBool('use_cloud_runner') ?? true,
      useRemote: prefs.getBool('use_remote') ?? false,
      remoteUrl: prefs.getString('remote_url') ?? 'http://192.168.1.10:8787',
      aiProviderId: preset.id,
      aiModel: prefs.getString('ai_model') ?? preset.defaultModel,
      aiBaseUrl: prefs.getString('ai_base_url') ?? preset.defaultBaseUrl,
    );

    await reloadWorkspaceFromDisk(seedIfEmpty: true);
    log('KodaLith 4.0 ready. Ketik "help" untuk daftar perintah.', 'sys');
    log('HTML preview offline aktif. Python/JS/C++/Java/Go/dll otomatis jalan via Cloud Runner.', 'dim');
  }

  Future<void> reloadWorkspaceFromDisk({bool seedIfEmpty = false}) async {
    if (kIsWeb || state.rootDir.isEmpty) return;
    final dir = Directory(state.rootDir);
    if (!await dir.exists()) await dir.create(recursive: true);

    var found = await _scanFiles(dir);
    if (found.isEmpty && seedIfEmpty) {
      await _writeDisk('main.py', 'def greet(name: str) -> str:\n    return f"Hello, {name}!"\n\nif __name__ == "__main__":\n    for i in range(1, 4):\n        print(f"[{i}] {greet(\'KodaLith\')}")\n');
      await _writeDisk(
        'index.html',
        '<!DOCTYPE html>\n'
            '<html lang="id">\n'
            '<head>\n'
            '  <meta charset="UTF-8">\n'
            '  <meta name="viewport" content="width=device-width, initial-scale=1.0">\n'
            '  <title>KodaLith Preview</title>\n'
            '  <link rel="stylesheet" href="style.css">\n'
            '</head>\n'
            '<body>\n'
            '  <main class="card">\n'
            '    <h1>KodaLith Live HTML</h1>\n'
            '    <p>Edit kode HTML/CSS/JS lalu tekan Run untuk preview offline.</p>\n'
            '    <button onclick="halo()">Test Console</button>\n'
            '  </main>\n'
            '  <script>\n'
            '    function halo() {\n'
            '      console.log("Tombol diklik dari WebView!");\n'
            '    }\n'
            '  </script>\n'
            '</body>\n'
            '</html>\n',
      );
      await _writeDisk(
        'style.css',
        'body { font-family: system-ui, sans-serif; margin: 0; padding: 24px; background: #0c0f14; color: #e3e8f0; }\n'
            '.card { background: #171c24; border: 1px solid #262e3b; border-radius: 10px; padding: 20px; }\n'
            'h1 { margin-top: 0; font-size: 20px; color: #4c8dff; }\n'
            'button { padding: 10px 16px; border: 0; border-radius: 8px; background: #34d399; color: #0c0f14; font-weight: 600; }\n',
      );
      await _writeDisk('main.cpp', '#include <iostream>\n#include <vector>\n\nint main() {\n    std::vector<int> nums = {1, 2, 3};\n    for (int n : nums) {\n        std::cout << "Item: " << n << std::endl;\n    }\n    return 0;\n}\n');
      found = await _scanFiles(dir);
    }

    final nextActive = (state.activePath != null && found.any((f) => f.path == state.activePath))
        ? state.activePath
        : (found.isNotEmpty ? found.first.path : null);
    final nextTabs = state.tabs.where((t) => found.any((f) => f.path == t)).toList();
    if (nextTabs.isEmpty && nextActive != null) nextTabs.add(nextActive);

    state = state.copyWith(files: found, tabs: nextTabs, activePath: nextActive);
    _checkDiagnostics();
  }

  Future<List<WorkspaceFile>> _scanFiles(Directory root) async {
    final out = <WorkspaceFile>[];
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is File) {
        final stat = await e.stat();
        if (stat.size > 512 * 1024) continue;
        final rel = p.relative(e.path, from: root.path).replaceAll('\\', '/');
        try {
          out.add(WorkspaceFile(path: rel, content: await e.readAsString()));
        } catch (_) {}
      }
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  Future<void> _writeDisk(String relPath, String content) async {
    if (kIsWeb || state.rootDir.isEmpty) return;
    final full = PathGuard.resolveSafe(state.rootDir, relPath);
    final f = File(full);
    await f.parent.create(recursive: true);
    await f.writeAsString(content);
  }

  void openFile(String path) {
    final tabs = List<String>.from(state.tabs);
    if (!tabs.contains(path)) tabs.add(path);
    state = state.copyWith(tabs: tabs, activePath: path);
    _checkDiagnostics();
  }

  void closeTab(String path) {
    final tabs = List<String>.from(state.tabs)..remove(path);
    final next = state.activePath == path ? (tabs.isNotEmpty ? tabs.last : null) : state.activePath;
    state = state.copyWith(tabs: tabs, activePath: next);
    _checkDiagnostics();
  }

  void updateContent(String path, String content) {
    final list = state.files.map((f) => f.path == path ? WorkspaceFile(path: f.path, content: content, dirty: true) : f).toList();
    state = state.copyWith(files: list);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _checkDiagnostics);
  }

  void _checkDiagnostics() {
    final f = state.activeFile;
    if (f == null) {
      state = state.copyWith(diagnostics: const []);
      return;
    }
    final runtime = state.diagnostics.where((d) => d.source != 'static').toList();
    final statics = CodeDiagnosticsEngine.analyze(f.content, f.lang);
    state = state.copyWith(diagnostics: [...statics, ...runtime]);
  }

  Future<void> createFile(String relPath) async {
    final clean = relPath.trim().replaceAll('\\', '/');
    if (!PathGuard.isSafeRelative(clean)) {
      log('Nama file tidak valid: $clean', 'err');
      return;
    }
    if (state.files.any((f) => f.path == clean)) {
      openFile(clean);
      return;
    }
    await _writeDisk(clean, '');
    await reloadWorkspaceFromDisk();
    openFile(clean);
  }

  Future<void> renameFile(String oldRel, String newRel) async {
    final clean = newRel.trim().replaceAll('\\', '/');
    if (!PathGuard.isSafeRelative(clean)) return;
    final src = PathGuard.resolveSafe(state.rootDir, oldRel);
    final dst = PathGuard.resolveSafe(state.rootDir, clean);
    await File(dst).parent.create(recursive: true);
    await File(src).rename(dst);
    final tabs = state.tabs.map((t) => t == oldRel ? clean : t).toList();
    final active = state.activePath == oldRel ? clean : state.activePath;
    state = state.copyWith(tabs: tabs, activePath: active);
    await reloadWorkspaceFromDisk();
  }

  Future<void> deleteFile(String relPath) async {
    if (!kIsWeb && state.rootDir.isNotEmpty) {
      final full = PathGuard.resolveSafe(state.rootDir, relPath);
      final f = File(full);
      if (await f.exists()) await f.delete();
    }
    await reloadWorkspaceFromDisk();
  }

  Future<void> saveAll() async {
    for (final f in state.files) {
      await _writeDisk(f.path, f.content);
    }
    state = state.copyWith(
      files: state.files.map((f) => WorkspaceFile(path: f.path, content: f.content, dirty: false)).toList(),
    );
  }

  void log(String text, String kind) {
    final list = List<TermLine>.from(state.term)..add(TermLine(text, kind));
    if (list.length > 500) list.removeRange(0, list.length - 500);

    List<CodeDiagnostic>? nextDiags;
    List<String>? nextRunErrs;

    if (kind == 'err') {
      nextRunErrs = List<String>.from(state.lastRunErrors)..add(text);
      if (nextRunErrs.length > 30) nextRunErrs.removeRange(0, nextRunErrs.length - 30);

      final parsed = CodeDiagnosticsEngine.parseStderr(text);
      if (parsed.isNotEmpty) {
        nextDiags = [...state.diagnostics, ...parsed];
      } else {
        // Check HTML WebView error: [html:error] ReferenceError... (line 12)
        final htmlMatch = RegExp(r'\[html:error\]\s*(.*?)(?:\s*\(line\s*(\d+)\))?$').firstMatch(text);
        if (htmlMatch != null) {
          final msg = htmlMatch.group(1) ?? text;
          final ln = int.tryParse(htmlMatch.group(2) ?? '1') ?? 1;
          nextDiags = [
            ...state.diagnostics,
            CodeDiagnostic(
              line: ln,
              column: 1,
              message: msg,
              level: DiagLevel.error,
              source: 'html-js',
            ),
          ];
        }
      }
    }

    state = state.copyWith(
      term: list,
      diagnostics: nextDiags,
      lastRunErrors: nextRunErrs,
    );
  }

  void clearTerm() => state = state.copyWith(term: const [], lastRunErrors: const []);

  void _clearRuntimeDiagnostics() {
    final statics = state.diagnostics.where((d) => d.source == 'static').toList();
    state = state.copyWith(diagnostics: statics, lastRunErrors: const [], lastRunExitCode: null);
  }

  void addAiMessage(AiChatMessage msg) {
    final next = List<AiChatMessage>.from(state.aiMessages)..add(msg);
    if (next.length > 30) next.removeRange(0, next.length - 30);
    state = state.copyWith(aiMessages: next);
  }

  void markAiMessageApplied(int index) {
    if (index < 0 || index >= state.aiMessages.length) return;
    final next = List<AiChatMessage>.from(state.aiMessages);
    next[index] = next[index].copyWith(applied: true);
    state = state.copyWith(aiMessages: next);
  }

  void clearAiChat() => state = state.copyWith(aiMessages: const []);

  Future<void> requestHtmlPreview(String relPath) async {
    await saveAll();
    _clearRuntimeDiagnostics();
    final normalized = relPath.trim().replaceAll('\\', '/');
    final match = state.files.where((f) => f.path == normalized).toList();
    if (match.isEmpty) {
      log('File HTML tidak ditemukan: $normalized', 'err');
      return;
    }
    state = state.copyWith(
      previewPath: match.first.path,
      previewSeq: state.previewSeq + 1,
    );
  }

  /// Returns true if the caller should switch to Terminal tab; false if HTML preview opened.
  Future<bool> runActiveFile() async {
    final f = state.activeFile;
    if (f == null || state.busy) return true;

    if (f.lang.isHtml) {
      await requestHtmlPreview(f.path);
      return false;
    }

    if (!f.lang.hasRunner) {
      log('${f.lang.name} hanya mendukung edit & diagnostics.', 'warn');
      return true;
    }

    await saveAll();
    _clearRuntimeDiagnostics();

    if (state.useRemote) {
      final stem = p.basenameWithoutExtension(f.name);
      final cmd = f.lang.runCommand!.replaceAll('{file}', f.path).replaceAll('{stem}', stem);
      await runShellCommand(cmd);
      return true;
    }

    if (state.useCloudRunner && WandboxRunner.supportedIds.contains(f.lang.id)) {
      state = state.copyWith(busy: true);
      log('\$ run ${f.path}', 'sys');
      await _runCloudCode(langId: f.lang.id, code: f.content, label: f.path);
      state = state.copyWith(busy: false);
      return true;
    }

    final stem = p.basenameWithoutExtension(f.name);
    final cmd = f.lang.runCommand!.replaceAll('{file}', f.path).replaceAll('{stem}', stem);
    await runShellCommand(cmd);
    return true;
  }

  Future<void> runShellCommand(String cmd) async {
    final trimmed = cmd.trim();
    if (trimmed.isEmpty || state.busy) return;
    await saveAll();
    _clearRuntimeDiagnostics();

    final hist = List<String>.from(state.history);
    if (hist.isEmpty || hist.last != trimmed) hist.add(trimmed);
    if (hist.length > 50) hist.removeAt(0);

    log('\$ $trimmed', 'sys');
    state = state.copyWith(busy: true, history: hist);

    final tokens = _tokenizeCommand(trimmed);
    if (tokens.isNotEmpty) {
      final head = tokens.first.toLowerCase();
      if (head == 'preview' || head == 'html' || head == 'open') {
        final target = tokens.length > 1
            ? tokens[1]
            : (state.activeFile?.lang.isHtml == true ? state.activeFile!.path : 'index.html');
        final rel = _resolveWorkspaceRel(target);
        state = state.copyWith(busy: false);
        await requestHtmlPreview(rel);
        return;
      }
    }

    if (state.useRemote) {
      await _runRemote(trimmed);
      state = state.copyWith(busy: false);
      return;
    }

    if (state.useCloudRunner && tokens.isNotEmpty) {
      final langId = WandboxRunner.langIdFromCommand(tokens.first);
      if (langId != null) {
        final handled = await _tryCloudFromCommand(langId, tokens);
        if (handled) {
          state = state.copyWith(busy: false);
          return;
        }
      }
    }

    final res = await _shell.run(
      rawCommand: trimmed,
      workspaceRoot: state.rootDir,
      currentDir: state.cwd,
      onLog: log,
      onClear: clearTerm,
    );
    state = state.copyWith(cwd: res.cwd, busy: false, lastRunExitCode: res.exitCode);
    if (res.filesChanged) await reloadWorkspaceFromDisk();
  }

  Future<bool> _tryCloudFromCommand(String langId, List<String> tokens) async {
    if (tokens.length >= 3 && (tokens[1] == '-c' || tokens[1] == '-e')) {
      final snippet = _unquote(tokens.sublist(2).join(' '));
      await _runCloudCode(langId: langId, code: snippet, label: '${tokens.first} ${tokens[1]}');
      return true;
    }

    String? fileArg;
    for (var i = 1; i < tokens.length; i++) {
      final tok = tokens[i];
      if (tok == 'run' && i == 1) continue;
      if (tok.startsWith('-')) continue;
      fileArg = tok;
      break;
    }

    if (fileArg == null) {
      if (state.activeFile != null && state.activeFile!.lang.id == langId) {
        await _runCloudCode(langId: langId, code: state.activeFile!.content, label: state.activeFile!.path);
        return true;
      }
      log('Contoh: ${tokens.first} main.${_defaultExt(langId)} atau ${tokens.first} -c "print(1+2)"', 'warn');
      return true;
    }

    final rel = _resolveWorkspaceRel(fileArg);
    WorkspaceFile? found;
    for (final f in state.files) {
      if (f.path == rel || f.path == fileArg || f.name == fileArg) {
        found = f;
        break;
      }
    }

    if (found == null) {
      log('File tidak ditemukan di workspace: $fileArg', 'err');
      return true;
    }

    await _runCloudCode(langId: langId, code: found.content, label: found.path);
    return true;
  }

  Future<void> _runCloudCode({
    required String langId,
    required String code,
    required String label,
  }) async {
    log('[cloud] Menjalankan $label ($langId)...', 'dim');
    try {
      final res = await _cloudRunner.execute(langId: langId, code: code);
      log('[cloud] compiler: ${res.compiler}', 'dim');
      if (res.compilerOutput.trim().isNotEmpty) {
        for (final l in res.compilerOutput.trimRight().split('\n')) {
          log(l, 'warn');
        }
      }
      if (res.stdout.isNotEmpty) {
        for (final l in res.stdout.trimRight().split('\n')) {
          log(l, 'out');
        }
      }
      if (res.stderr.isNotEmpty) {
        for (final l in res.stderr.trimRight().split('\n')) {
          log(l, 'err');
        }
      }
      if (res.stdout.trim().isEmpty && res.stderr.trim().isEmpty) {
        log('(tidak ada output)', 'dim');
      }
      state = state.copyWith(lastRunExitCode: res.exitCode);
      log(res.exitCode == 0 ? 'exit 0' : 'exit ${res.exitCode}', res.exitCode == 0 ? 'ok' : 'err');
    } catch (e) {
      state = state.copyWith(lastRunExitCode: 1);
      log('Cloud Runner gagal: $e', 'err');
      log('Pastikan internet aktif, atau aktifkan Remote Server di Settings.', 'warn');
    }
  }

  String _resolveWorkspaceRel(String input) {
    final cleaned = _unquote(input).replaceAll('\\', '/');
    if (cleaned.startsWith('/')) return cleaned.substring(1);
    if (state.rootDir.isEmpty || state.cwd.isEmpty) return cleaned;
    final joined = p.normalize(p.join(state.cwd, cleaned));
    final rel = p.relative(joined, from: state.rootDir).replaceAll('\\', '/');
    return rel == '.' ? cleaned : rel;
  }

  String _defaultExt(String langId) {
    return switch (langId) {
      'python' => 'py',
      'javascript' => 'js',
      'typescript' => 'ts',
      'cpp' => 'cpp',
      'c' => 'c',
      'java' => 'java',
      'go' => 'go',
      'rust' => 'rs',
      'php' => 'php',
      'ruby' => 'rb',
      'lua' => 'lua',
      'perl' => 'pl',
      'swift' => 'swift',
      'csharp' => 'cs',
      'bash' => 'sh',
      'sql' => 'sql',
      _ => 'txt',
    };
  }

  String _unquote(String s) {
    if (s.length >= 2 &&
        ((s.startsWith('"') && s.endsWith('"')) || (s.startsWith("'") && s.endsWith("'")))) {
      return s.substring(1, s.length - 1);
    }
    return s;
  }

  List<String> _tokenizeCommand(String input) {
    final re = RegExp(r'''"[^"]*"|'[^']*'|\S+''');
    return re.allMatches(input).map((m) => m.group(0)!).toList();
  }

  Future<void> _runRemote(String cmd) async {
    final base = state.remoteUrl.trim().replaceAll(RegExp(r'/+$'), '');
    try {
      final res = await http
          .post(
            Uri.parse('$base/api/run'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'command': cmd,
              'files': state.files.map((f) => {'path': f.path, 'content': f.content}).toList(),
            }),
          )
          .timeout(const Duration(minutes: 5));
      if (res.statusCode != 200) {
        log('HTTP ${res.statusCode}: ${res.body}', 'err');
        state = state.copyWith(lastRunExitCode: 1);
        return;
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final out = (data['stdout'] ?? '').toString();
      final err = (data['stderr'] ?? '').toString();
      final code = (data['exit_code'] ?? -1) as int;
      for (final l in out.split('\n')) {
        if (l.isNotEmpty) log(l, 'out');
      }
      for (final l in err.split('\n')) {
        if (l.isNotEmpty) log(l, 'err');
      }
      state = state.copyWith(lastRunExitCode: code);
      log(code == 0 ? 'exit 0' : 'exit $code', code == 0 ? 'ok' : 'err');
    } catch (e) {
      state = state.copyWith(lastRunExitCode: 1);
      log('Remote error: $e', 'err');
    }
  }

  Future<void> pingRemote() async {
    final base = state.remoteUrl.trim().replaceAll(RegExp(r'/+$'), '');
    try {
      final r = await http.get(Uri.parse('$base/api/health')).timeout(const Duration(seconds: 4));
      log(r.statusCode == 200 ? 'Remote online ($base)' : 'Remote HTTP ${r.statusCode}', r.statusCode == 200 ? 'ok' : 'err');
    } catch (e) {
      log('Remote offline: $e', 'err');
    }
  }

  void toggleWrap() => state = state.copyWith(wordWrap: !state.wordWrap);

  Future<void> setFontSize(double v) async {
    final c = v.clamp(10.0, 22.0);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('font_size', c);
    state = state.copyWith(fontSize: c);
  }

  Future<void> setEditorTheme(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('editor_theme_id', id);
    state = state.copyWith(editorThemeId: id);
  }

  Future<void> setUseCloudRunner(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('use_cloud_runner', v);
    state = state.copyWith(useCloudRunner: v);
  }

  Future<void> setUseRemote(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('use_remote', v);
    state = state.copyWith(useRemote: v);
  }

  Future<void> setRemoteUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('remote_url', url.trim());
    state = state.copyWith(remoteUrl: url.trim());
  }

  Future<void> selectAiProvider(AiProviderPreset preset) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ai_provider_id', preset.id);
    await prefs.setString('ai_model', preset.defaultModel);
    await prefs.setString('ai_base_url', preset.defaultBaseUrl);
    state = state.copyWith(
      aiProviderId: preset.id,
      aiModel: preset.defaultModel,
      aiBaseUrl: preset.defaultBaseUrl,
    );
  }

  Future<void> setAiModel(String v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ai_model', v.trim());
    state = state.copyWith(aiModel: v.trim());
  }

  Future<void> setAiBaseUrl(String v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ai_base_url', v.trim());
    state = state.copyWith(aiBaseUrl: v.trim());
  }

  Future<void> saveAiKey(String id, String key) => _secure.write(key: 'kodalith_key_$id', value: key.trim());
  Future<String?> readAiKey(String id) => _secure.read(key: 'kodalith_key_$id');
}

final ideProvider = StateNotifierProvider<IdeController, IdeState>((ref) => IdeController()..init());
