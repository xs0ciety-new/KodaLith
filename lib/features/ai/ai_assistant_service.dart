import 'dart:convert';
import 'package:http/http.dart' as http;
import '../diagnostics/code_diagnostics.dart';

enum AiApiFormat { gemini, openAiCompatible }

class AiChatMessage {
  final String role; // 'user' | 'assistant'
  final String text;
  final String? codeBlock;
  final String? targetFile;
  final bool applied;

  const AiChatMessage({
    required this.role,
    required this.text,
    this.codeBlock,
    this.targetFile,
    this.applied = false,
  });

  AiChatMessage copyWith({bool? applied}) => AiChatMessage(
        role: role,
        text: text,
        codeBlock: codeBlock,
        targetFile: targetFile,
        applied: applied ?? this.applied,
      );
}

class AiDiffStats {
  final int added;
  final int removed;
  const AiDiffStats(this.added, this.removed);
}

class AiProviderPreset {
  final String id;
  final String name;
  final AiApiFormat format;
  final String defaultModel;
  final String defaultBaseUrl;
  final String keyUrl;
  final String guide;
  final bool requiresKey;

  const AiProviderPreset({
    required this.id,
    required this.name,
    required this.format,
    required this.defaultModel,
    required this.defaultBaseUrl,
    required this.keyUrl,
    required this.guide,
    this.requiresKey = true,
  });

  static const List<AiProviderPreset> all = [
    AiProviderPreset(
      id: 'gemini',
      name: 'Google Gemini',
      format: AiApiFormat.gemini,
      defaultModel: 'gemini-2.0-flash',
      defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta',
      keyUrl: 'https://aistudio.google.com/apikey',
      guide: 'Login Google di aistudio.google.com/apikey -> Create API key -> salin key (AIza...).',
    ),
    AiProviderPreset(
      id: 'groq',
      name: 'Groq',
      format: AiApiFormat.openAiCompatible,
      defaultModel: 'llama-3.3-70b-versatile',
      defaultBaseUrl: 'https://api.groq.com/openai/v1',
      keyUrl: 'https://console.groq.com/keys',
      guide: 'Login di console.groq.com/keys -> Create API Key -> salin key (gsk_...).',
    ),
    AiProviderPreset(
      id: 'openrouter',
      name: 'OpenRouter',
      format: AiApiFormat.openAiCompatible,
      defaultModel: 'google/gemini-2.0-flash-exp:free',
      defaultBaseUrl: 'https://openrouter.ai/api/v1',
      keyUrl: 'https://openrouter.ai/keys',
      guide: 'Login di openrouter.ai/keys -> Create Key -> salin key (sk-or-...). Model :free tersedia.',
    ),
    AiProviderPreset(
      id: 'openai',
      name: 'OpenAI',
      format: AiApiFormat.openAiCompatible,
      defaultModel: 'gpt-4o-mini',
      defaultBaseUrl: 'https://api.openai.com/v1',
      keyUrl: 'https://platform.openai.com/api-keys',
      guide: 'Login di platform.openai.com/api-keys -> Create new secret key.',
    ),
    AiProviderPreset(
      id: 'deepseek',
      name: 'DeepSeek',
      format: AiApiFormat.openAiCompatible,
      defaultModel: 'deepseek-coder',
      defaultBaseUrl: 'https://api.deepseek.com/v1',
      keyUrl: 'https://platform.deepseek.com/api_keys',
      guide: 'Login di platform.deepseek.com/api_keys -> Create API key -> salin key.',
    ),
    AiProviderPreset(
      id: 'custom',
      name: 'Custom / Ollama',
      format: AiApiFormat.openAiCompatible,
      defaultModel: 'qwen2.5-coder:7b',
      defaultBaseUrl: 'http://192.168.1.10:11434/v1',
      keyUrl: 'https://ollama.com',
      guide: 'Isi Base URL server OpenAI-compatible (mis. Ollama lokal di LAN). API key opsional.',
      requiresKey: false,
    ),
  ];

  static AiProviderPreset byId(String id) =>
      all.firstWhere((p) => p.id == id, orElse: () => all.first);
}

class AiAssistantService {
  static final _sensitive = [
    RegExp(r'(^|/)\.env($|\.)', caseSensitive: false),
    RegExp(r'\.(jks|keystore|p12|pem|key)$', caseSensitive: false),
    RegExp(r'key\.properties$', caseSensitive: false),
  ];

  static bool isSensitive(String path) => _sensitive.any((r) => r.hasMatch(path));

  static String? extractCodeBlock(String text) {
    final m = RegExp(r'```[^\n`]*\n([\s\S]*?)```').firstMatch(text);
    return m?.group(1)?.trimRight();
  }

  static AiDiffStats computeDiffStats(String oldCode, String newCode) {
    final oldLines = oldCode.split('\n');
    final newLines = newCode.split('\n');
    final oldSet = oldLines.toSet();
    final newSet = newLines.toSet();
    final added = newLines.where((l) => !oldSet.contains(l)).length;
    final removed = oldLines.where((l) => !newSet.contains(l)).length;
    return AiDiffStats(added, removed);
  }

  static String _withLineNumbers(String code) {
    final lines = code.split('\n');
    final width = lines.length.toString().length;
    return List.generate(
      lines.length,
      (i) => '${(i + 1).toString().padLeft(width)} | ${lines[i]}',
    ).join('\n');
  }

  Future<String> ask({
    required AiProviderPreset preset,
    required String apiKey,
    required String model,
    required String baseUrl,
    required String instruction,
    required String filePath,
    required String langName,
    required String code,
    required List<String> workspacePaths,
    required List<CodeDiagnostic> diagnostics,
    required List<String> recentErrors,
    required List<AiChatMessage> history,
  }) async {
    if (preset.requiresKey && apiKey.trim().isEmpty) {
      throw StateError('API key ${preset.name} belum diisi di Settings.');
    }
    if (isSensitive(filePath)) {
      throw StateError('File sensitif ($filePath) diblokir agar tidak terkirim ke API.');
    }

    final clipped = code.length > 18000
        ? '${code.substring(0, 18000)}\n// ... truncated'
        : code;
    final numbered = _withLineNumbers(clipped);
    final fileTree = workspacePaths.take(40).join(', ');
    final diagTxt = diagnostics.isEmpty
        ? 'Tidak ada error statis.'
        : diagnostics.take(20).map((d) => '- Line ${d.line}:${d.column} [${d.source}] ${d.message}').join('\n');
    final errTxt = recentErrors.isEmpty
        ? 'Tidak ada error terminal/preview terbaru.'
        : recentErrors.take(25).join('\n');

    final systemContext = '''
Kamu adalah asisten coding KodaLith di dalam APK Android.
Jawab singkat, langsung ke inti, Bahasa Indonesia.
Kamu melihat isi file aktif lengkap dengan nomor baris, daftar file workspace, diagnostics statis, error compiler/runtime terminal, dan console.error HTML WebView.
Aturan:
- Jika memperbaiki atau menulis ulang file, WAJIB sertakan SATU blok kode penuh (```bahasa ... ```) yang siap langsung diterapkan ke editor.
- Jika sebelumnya kamu sudah menulis kode lalu user mengirim error hasil run, analisis baris errornya secara tepat dan perbaiki langsung tanpa mengulang error yang sama.

Workspace files: $fileTree
Active file: $filePath ($langName)
Static & Runtime Diagnostics:
$diagTxt

Recent Terminal / HTML Console Errors:
$errTxt

Current Code ($filePath):
```
$numbered
```
''';

    // Include last 6 turns of conversation history so AI sees the code it wrote before
    final recentTurns = history.length > 6 ? history.sublist(history.length - 6) : history;

    if (preset.format == AiApiFormat.gemini) {
      final mdl = model.trim().isEmpty ? preset.defaultModel : model.trim();
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$mdl:generateContent?key=${Uri.encodeQueryComponent(apiKey.trim())}',
      );
      final contents = <Map<String, dynamic>>[
        for (final m in recentTurns)
          {
            'role': m.role == 'assistant' ? 'model' : 'user',
            'parts': [
              {'text': m.text},
            ],
          },
        {
          'role': 'user',
          'parts': [
            {'text': '$systemContext\n\nTugas user: $instruction'},
          ],
        },
      ];
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'contents': contents}),
          )
          .timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}: ${res.body}');
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final parts = (data['candidates']?[0]?['content']?['parts'] as List<dynamic>? ?? []);
      return parts.map((e) => (e['text'] ?? '').toString()).join('\n').trim();
    }

    final base = (baseUrl.trim().isEmpty ? preset.defaultBaseUrl : baseUrl.trim())
        .replaceAll(RegExp(r'/+$'), '');
    final mdl = model.trim().isEmpty ? preset.defaultModel : model.trim();
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (apiKey.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${apiKey.trim()}';
    }

    final messages = <Map<String, String>>[
      {'role': 'system', 'content': systemContext},
      for (final m in recentTurns)
        {'role': m.role, 'content': m.text},
      {'role': 'user', 'content': instruction},
    ];

    final res = await http
        .post(
          Uri.parse('$base/chat/completions'),
          headers: headers,
          body: jsonEncode({'model': mdl, 'messages': messages}),
        )
        .timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}: ${res.body}');
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (data['choices']?[0]?['message']?['content'] ?? '').toString().trim();
  }
}
