import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/theme/ide_theme.dart';
import '../../state/ide_store.dart';

/// Lightweight offline HTML/CSS/JS live preview using Android's system WebView.
/// Automatically inlines local relative CSS & JS files from the workspace and
/// forwards console.log / console.warn / console.error to the Terminal.
class HtmlPreviewScreen extends StatefulWidget {
  final String htmlPath;
  final List<WorkspaceFile> workspaceFiles;
  final void Function(String line, String kind) onConsoleLog;

  const HtmlPreviewScreen({
    super.key,
    required this.htmlPath,
    required this.workspaceFiles,
    required this.onConsoleLog,
  });

  @override
  State<HtmlPreviewScreen> createState() => _HtmlPreviewScreenState();
}

class _HtmlPreviewScreenState extends State<HtmlPreviewScreen> {
  late final WebViewController _controller;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..addJavaScriptChannel(
        'KodaLithConsole',
        onMessageReceived: (msg) {
          try {
            final map = jsonDecode(msg.message) as Map<String, dynamic>;
            final level = (map['level'] ?? 'log').toString();
            final text = (map['text'] ?? '').toString();
            final kind = switch (level) {
              'error' => 'err',
              'warn' => 'warn',
              _ => 'out',
            };
            widget.onConsoleLog('[html:$level] $text', kind);
          } catch (_) {
            widget.onConsoleLog('[html] ${msg.message}', 'out');
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (prog) {
            if (mounted) setState(() => _progress = prog);
          },
        ),
      );
    _loadHtml();
  }

  String _findWorkspaceContent(String relFromHtml) {
    if (relFromHtml.startsWith('http://') ||
        relFromHtml.startsWith('https://') ||
        relFromHtml.startsWith('//') ||
        relFromHtml.startsWith('data:')) {
      return '';
    }
    final cleanRef = relFromHtml.split('?').first.split('#').first;
    final baseDir = p.dirname(widget.htmlPath);
    final normalized = p.posix
        .normalize(baseDir == '.' ? cleanRef : '$baseDir/$cleanRef')
        .replaceAll('\\', '/');
    for (final f in widget.workspaceFiles) {
      if (f.path == normalized || f.path == cleanRef) {
        return f.content;
      }
    }
    return '';
  }

  String _buildBundledHtml() {
    final target = widget.workspaceFiles.firstWhere(
      (f) => f.path == widget.htmlPath,
      orElse: () => WorkspaceFile(path: widget.htmlPath, content: ''),
    );
    var html = target.content;

    // Inline local <link rel="stylesheet" href="...">
    final linkRe = RegExp(
      r'<link\b[^>]*href=["\x27]([^"\x27]+)["\x27][^>]*>',
      caseSensitive: false,
    );
    html = html.replaceAllMapped(linkRe, (m) {
      final tag = m.group(0) ?? '';
      if (!tag.toLowerCase().contains('stylesheet')) return tag;
      final href = m.group(1) ?? '';
      final css = _findWorkspaceContent(href);
      if (css.isEmpty) return tag;
      return '<style>\n$css\n</style>';
    });

    // Inline local <script src="..."></script>
    final scriptRe = RegExp(
      r'<script\b[^>]*src=["\x27]([^"\x27]+)["\x27][^>]*>\s*</script>',
      caseSensitive: false,
    );
    html = html.replaceAllMapped(scriptRe, (m) {
      final src = m.group(1) ?? '';
      final js = _findWorkspaceContent(src);
      if (js.isEmpty) return m.group(0) ?? '';
      return '<script>\n$js\n</script>';
    });

    // Inject lightweight console bridge to mirror logs/errors to KodaLith Terminal
    const bridge = '''
<script>
(function() {
  function send(level, args) {
    try {
      var text = Array.prototype.slice.call(args).map(function(a) {
        if (typeof a === 'object') {
          try { return JSON.stringify(a); } catch (_) { return String(a); }
        }
        return String(a);
      }).join(' ');
      if (window.KodaLithConsole) {
        window.KodaLithConsole.postMessage(JSON.stringify({ level: level, text: text }));
      }
    } catch (_) {}
  }
  ['log', 'warn', 'error'].forEach(function(lv) {
    var orig = console[lv];
    console[lv] = function() {
      send(lv, arguments);
      if (orig) orig.apply(console, arguments);
    };
  });
  window.addEventListener('error', function(e) {
    send('error', [e.message + ' (line ' + e.lineno + ')']);
  });
})();
</script>
''';

    final headIdx = html.toLowerCase().indexOf('<head>');
    if (headIdx != -1) {
      return html.replaceRange(headIdx + 6, headIdx + 6, '\n$bridge');
    }
    return '$bridge\n$html';
  }

  Future<void> _loadHtml() async {
    final bundled = _buildBundledHtml();
    await _controller.loadHtmlString(bundled);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          p.basename(widget.htmlPath),
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh, size: 19),
            onPressed: _loadHtml,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _progress < 100
              ? LinearProgressIndicator(
                  value: _progress / 100,
                  minHeight: 2,
                  color: IdeColors.accent,
                  backgroundColor: IdeColors.border,
                )
              : const Divider(height: 1, thickness: 1, color: IdeColors.border),
        ),
      ),
      body: WebViewWidget(controller: _controller),
    );
  }
}
