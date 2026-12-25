import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../core/theme/ide_theme.dart';
import '../features/ai/ai_assistant_service.dart';
import '../features/diagnostics/code_diagnostics.dart';
import '../features/editor/code_editor_pane.dart';
import '../features/preview/html_preview_screen.dart';
import '../features/tools/dev_tools_screen.dart';
import '../state/ide_store.dart';

class KodaLithShell extends ConsumerStatefulWidget {
  const KodaLithShell({super.key});

  @override
  ConsumerState<KodaLithShell> createState() => _KodaLithShellState();
}

class _KodaLithShellState extends ConsumerState<KodaLithShell> {
  int _nav = 0; // 0: Editor, 1: Terminal, 2: Tools, 3: Settings
  int _histIdx = -1;
  CursorPos _cursor = const CursorPos(1, 1);
  final GlobalKey<CodeEditorPaneState> _editorKey = GlobalKey();
  final _cmdCtrl = TextEditingController();
  final _termScroll = ScrollController();
  final _remoteCtrl = TextEditingController();
  final _aiKeyCtrl = TextEditingController();
  final _aiModelCtrl = TextEditingController();
  final _aiBaseCtrl = TextEditingController();
  bool _settingsLoaded = false;

  @override
  void dispose() {
    _cmdCtrl.dispose();
    _termScroll.dispose();
    _remoteCtrl.dispose();
    _aiKeyCtrl.dispose();
    _aiModelCtrl.dispose();
    _aiBaseCtrl.dispose();
    super.dispose();
  }

  void _promptNewFile() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('File baru', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          decoration: const InputDecoration(hintText: 'src/app.py atau index.html'),
          onSubmitted: (v) {
            ref.read(ideProvider.notifier).createFile(v);
            Navigator.pop(ctx);
          },
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              ref.read(ideProvider.notifier).createFile(ctrl.text);
              Navigator.pop(ctx);
            },
            child: const Text('Buat'),
          ),
        ],
      ),
    );
  }

  void _promptRename(String oldPath) {
    final ctrl = TextEditingController(text: oldPath);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ganti nama', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              ref.read(ideProvider.notifier).renameFile(oldPath, ctrl.text);
              Navigator.pop(ctx);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  void _openAiDialog({String? initialPrompt}) {
    final promptCtrl = TextEditingController(text: initialPrompt ?? '');
    final chatScroll = ScrollController();
    bool loading = false;
    String? errorText;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: IdeColors.chrome,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
        side: BorderSide(color: IdeColors.border),
      ),
      builder: (ctx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final st = sheetRef.watch(ideProvider);
          final c = sheetRef.read(ideProvider.notifier);
          final preset = AiProviderPreset.byId(st.aiProviderId);
          final hasErrs = st.diagnostics.isNotEmpty || st.lastRunErrors.isNotEmpty;

          Future<void> send(String text, StateSetter setSheet) async {
            final clean = text.trim();
            final f = st.activeFile;
            if (f == null || clean.isEmpty || loading) return;

            promptCtrl.clear();
            c.addAiMessage(AiChatMessage(role: 'user', text: clean));
            setSheet(() {
              loading = true;
              errorText = null;
            });

            try {
              final key = await c.readAiKey(preset.id) ?? '';
              final reply = await AiAssistantService().ask(
                preset: preset,
                apiKey: key,
                model: st.aiModel,
                baseUrl: st.aiBaseUrl,
                instruction: clean,
                filePath: f.path,
                langName: f.lang.name,
                code: f.content,
                workspacePaths: st.files.map((e) => e.path).toList(),
                diagnostics: st.diagnostics,
                recentErrors: st.lastRunErrors,
                history: st.aiMessages,
              );
              final codeBlock = AiAssistantService.extractCodeBlock(reply);
              c.addAiMessage(AiChatMessage(
                role: 'assistant',
                text: reply,
                codeBlock: codeBlock,
                targetFile: f.path,
              ));
            } catch (e) {
              setSheet(() => errorText = e.toString().replaceFirst('Bad state: ', ''));
            } finally {
              if (ctx.mounted) setSheet(() => loading = false);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (chatScroll.hasClients) {
                  chatScroll.animateTo(
                    chatScroll.position.maxScrollExtent,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                  );
                }
              });
            }
          }

          return StatefulBuilder(
            builder: (ctx, setSheet) => SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 12,
                  right: 12,
                  top: 10,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 12,
                ),
                child: SizedBox(
                  height: MediaQuery.of(ctx).size.height * 0.72,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: hasErrs ? IdeColors.err : IdeColors.ok,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'AI · ${preset.name}',
                                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  '${st.activeFile?.path ?? "-"} · ${st.diagnostics.length} issue · ${st.lastRunErrors.length} err run',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: IdeColors.textDim),
                                ),
                              ],
                            ),
                          ),
                          if (st.aiMessages.isNotEmpty)
                            IconButton(
                              tooltip: 'Reset chat',
                              icon: const Icon(Icons.refresh, size: 18, color: IdeColors.textDim),
                              onPressed: c.clearAiChat,
                            ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const Divider(height: 12, color: IdeColors.border),
                      // Message history
                      Expanded(
                        child: st.aiMessages.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Text(
                                    'AI otomatis melihat isi file aktif (dengan nomor baris), daftar file workspace, diagnostics, error compiler/terminal, dan console.error HTML.\n\nSetiap balasan kode bisa langsung diterapkan atau dijalankan ulang.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 12.5, height: 1.5, color: IdeColors.textDim),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                controller: chatScroll,
                                itemCount: st.aiMessages.length,
                                itemBuilder: (_, i) {
                                  final m = st.aiMessages[i];
                                  final isUser = m.role == 'user';
                                  final currentCode = st.activeFile?.content ?? '';
                                  final diff = m.codeBlock != null
                                      ? AiAssistantService.computeDiffStats(currentCode, m.codeBlock!)
                                      : null;

                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: isUser ? IdeColors.elevated : IdeColors.bg,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isUser ? IdeColors.border : IdeColors.accent.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isUser ? 'Kamu' : preset.name,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: isUser ? IdeColors.textDim : IdeColors.accent,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        SelectableText(
                                          m.text,
                                          style: const TextStyle(fontSize: 12.5, height: 1.45, color: IdeColors.text),
                                        ),
                                        if (m.codeBlock != null && diff != null) ...[
                                          const SizedBox(height: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: IdeColors.surface,
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(color: IdeColors.border),
                                            ),
                                            child: Row(
                                              children: [
                                                Text(
                                                  '+${diff.added}  -${diff.removed} baris',
                                                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: IdeColors.textDim),
                                                ),
                                                const Spacer(),
                                                if (m.applied)
                                                  const Text('Diterapkan', style: TextStyle(fontSize: 11, color: IdeColors.ok))
                                                else ...[
                                                  TextButton(
                                                    style: TextButton.styleFrom(
                                                      minimumSize: const Size(0, 28),
                                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                                    ),
                                                    onPressed: () {
                                                      _editorKey.currentState?.replaceText(m.codeBlock!);
                                                      c.updateContent(st.activePath!, m.codeBlock!);
                                                      c.markAiMessageApplied(i);
                                                    },
                                                    child: const Text('Terapkan', style: TextStyle(fontSize: 11.5)),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  FilledButton(
                                                    style: FilledButton.styleFrom(
                                                      backgroundColor: IdeColors.ok,
                                                      foregroundColor: Colors.black,
                                                      minimumSize: const Size(0, 28),
                                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                                    ),
                                                    onPressed: () async {
                                                      _editorKey.currentState?.replaceText(m.codeBlock!);
                                                      if (st.activePath != null) {
                                                        c.updateContent(st.activePath!, m.codeBlock!);
                                                      }
                                                      c.markAiMessageApplied(i);
                                                      Navigator.pop(ctx);
                                                      final openTerm = await c.runActiveFile();
                                                      if (openTerm && mounted) setState(() => _nav = 1);
                                                    },
                                                    child: const Text('Terapkan & Run', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                      if (loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                              SizedBox(width: 8),
                              Text('Menganalisis kode & error...', style: TextStyle(fontSize: 12, color: IdeColors.textDim)),
                            ],
                          ),
                        ),
                      if (errorText != null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: IdeColors.errSoft,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: IdeColors.err.withValues(alpha: 0.4)),
                          ),
                          child: Text(errorText!, style: const TextStyle(fontSize: 11.5, color: IdeColors.err)),
                        ),
                      // Quick prompt chips
                      SizedBox(
                        height: 30,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final q in [
                              if (hasErrs) 'Perbaiki semua error di file ini dari hasil run terbaru.',
                              'Jelaskan kode ini singkat',
                              'Rapikan & optimalkan kode',
                              'Tambahkan fitur & validasi',
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  backgroundColor: IdeColors.elevated,
                                  side: const BorderSide(color: IdeColors.border),
                                  label: Text(q, style: const TextStyle(fontSize: 11, color: IdeColors.textDim)),
                                  onPressed: loading ? null : () => send(q, setSheet),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: promptCtrl,
                              style: const TextStyle(fontSize: 13),
                              decoration: const InputDecoration(hintText: 'Minta AI buat, ubah, atau perbaiki kode...'),
                              onSubmitted: (v) => send(v, setSheet),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton(
                            onPressed: loading ? null : () => send(promptCtrl.text, setSheet),
                            child: const Text('Kirim'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showDiagnostics(List<CodeDiagnostic> list, List<String> runErrs) {
    showModalBottomSheet(
      context: context,
      backgroundColor: IdeColors.chrome,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
        side: BorderSide(color: IdeColors.border),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('Problems (${list.length})', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: IdeColors.accent,
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    icon: const Icon(Icons.auto_fix_high, size: 15),
                    label: const Text('Fix dengan AI', style: TextStyle(fontSize: 12)),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _openAiDialog(
                        initialPrompt: 'Perbaiki semua error berikut berdasarkan kode yang aktif sekarang.',
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (list.isEmpty && runErrs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text('Tidak ada error terdeteksi.', style: TextStyle(fontSize: 12.5, color: IdeColors.textDim)),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ...list.map(
                        (d) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.error_outline,
                            size: 17,
                            color: d.level == DiagLevel.error ? IdeColors.err : IdeColors.warn,
                          ),
                          title: Text(d.message, style: const TextStyle(fontSize: 12.5)),
                          subtitle: Text(
                            'Baris ${d.line}:${d.column} · ${d.source}',
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: IdeColors.textDim),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(ideProvider);
    final c = ref.read(ideProvider.notifier);

    ref.listen<int>(ideProvider.select((st) => st.previewSeq), (prev, next) {
      if (next != (prev ?? 0)) {
        final st = ref.read(ideProvider);
        final path = st.previewPath;
        if (path != null && mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => HtmlPreviewScreen(
                htmlPath: path,
                workspaceFiles: st.files,
                onConsoleLog: c.log,
              ),
            ),
          );
        }
      }
    });

    final isWide = MediaQuery.of(context).size.width >= 900;
    final hasErrs = s.diagnostics.isNotEmpty || s.lastRunErrors.isNotEmpty;

    if (!_settingsLoaded) {
      _settingsLoaded = true;
      _remoteCtrl.text = s.remoteUrl;
      _aiModelCtrl.text = s.aiModel;
      _aiBaseCtrl.text = s.aiBaseUrl;
      c.readAiKey(s.aiProviderId).then((v) {
        if (v != null && mounted) _aiKeyCtrl.text = v;
      });
    }

    final mainContent = switch (_nav) {
      0 => _editorView(s, c),
      1 => _terminalView(s, c),
      2 => const DevToolsScreen(),
      _ => _settingsView(s, c),
    };

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            if (_nav == 0 && s.activeFile != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                margin: const EdgeInsets.only(right: 7),
                decoration: BoxDecoration(
                  color: s.activeFile!.lang.color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  s.activeFile!.lang.extTag,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: s.activeFile!.lang.color,
                  ),
                ),
              ),
            ],
            Expanded(
              child: Text(
                switch (_nav) {
                  0 => s.activeFile?.name ?? 'KodaLith',
                  1 => 'Terminal',
                  2 => 'Tools',
                  _ => 'Settings',
                },
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: _nav == 0 ? 'monospace' : null,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (_nav == 0) ...[
            IconButton(
              tooltip: 'Undo',
              icon: const Icon(Icons.undo, size: 18),
              visualDensity: VisualDensity.compact,
              onPressed: () => _editorKey.currentState?.undo(),
            ),
            IconButton(
              tooltip: 'Redo',
              icon: const Icon(Icons.redo, size: 18),
              visualDensity: VisualDensity.compact,
              onPressed: () => _editorKey.currentState?.redo(),
            ),
            Stack(
              alignment: Alignment.center,
              children: [
                IconButton(
                  tooltip: 'AI Assistant',
                  icon: const Icon(Icons.auto_awesome_outlined, size: 19),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _openAiDialog(),
                ),
                if (hasErrs)
                  Positioned(
                    right: 8,
                    top: 10,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(color: IdeColors.err, shape: BoxShape.circle),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: IdeColors.ok,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                ),
                icon: Icon(s.activeFile?.lang.isHtml == true ? Icons.open_in_browser : Icons.play_arrow, size: 16),
                label: Text(
                  s.activeFile?.lang.isHtml == true ? 'Preview' : 'Run',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                onPressed: s.busy
                    ? null
                    : () async {
                        final openTerm = await c.runActiveFile();
                        if (openTerm && mounted) setState(() => _nav = 1);
                      },
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 18),
              color: IdeColors.chrome,
              onSelected: (v) {
                if (v == 'find') _editorKey.currentState?.toggleFind();
                if (v == 'save') c.saveAll();
                if (v == 'wrap') c.toggleWrap();
                if (v == 'new') _promptNewFile();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'find', child: Text('Find & Replace')),
                const PopupMenuItem(value: 'save', child: Text('Save all')),
                PopupMenuItem(value: 'wrap', child: Text(s.wordWrap ? 'Disable word wrap' : 'Enable word wrap')),
                const PopupMenuItem(value: 'new', child: Text('New file')),
              ],
            ),
          ],
          if (_nav == 1) ...[
            if (hasErrs)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: IdeColors.err),
                icon: const Icon(Icons.auto_fix_high, size: 16),
                label: const Text('Fix AI', style: TextStyle(fontSize: 12)),
                onPressed: () => _openAiDialog(
                  initialPrompt: 'Perbaiki error yang muncul di terminal dari run terakhir.',
                ),
              ),
            IconButton(tooltip: 'Clear', icon: const Icon(Icons.delete_outline, size: 18), onPressed: c.clearTerm),
          ],
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: IdeColors.border),
        ),
      ),
      drawer: isWide
          ? null
          : Drawer(
              width: 265,
              backgroundColor: IdeColors.chrome,
              child: _explorer(s, c, closeOnTap: true),
            ),
      body: isWide
          ? Row(
              children: [
                SizedBox(width: 235, child: _explorer(s, c, closeOnTap: false)),
                const VerticalDivider(width: 1, thickness: 1, color: IdeColors.border),
                Expanded(child: mainContent),
              ],
            )
          : mainContent,
      bottomNavigationBar: Container(
        height: 52,
        decoration: const BoxDecoration(
          color: IdeColors.chrome,
          border: Border(top: BorderSide(color: IdeColors.border)),
        ),
        child: Row(
          children: [
            _navBtn(0, Icons.code, 'Editor'),
            _navBtn(1, Icons.terminal, 'Terminal'),
            _navBtn(2, Icons.build_outlined, 'Tools'),
            _navBtn(3, Icons.settings_outlined, 'Settings'),
          ],
        ),
      ),
    );
  }

  Widget _navBtn(int index, IconData icon, String label) {
    final active = _nav == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _nav = index),
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: active ? IdeColors.accent : Colors.transparent, width: 2)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: active ? IdeColors.text : IdeColors.textMuted),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(fontSize: 10.5, fontWeight: active ? FontWeight.w600 : FontWeight.w400, color: active ? IdeColors.text : IdeColors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _explorer(IdeState s, IdeController c, {required bool closeOnTap}) {
    return SafeArea(
      child: Column(
        children: [
          Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: IdeColors.border))),
            child: Row(
              children: [
                const Text('Workspace', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                const Spacer(),
                IconButton(tooltip: 'New file', icon: const Icon(Icons.note_add_outlined, size: 18), onPressed: _promptNewFile),
                IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh, size: 18), onPressed: c.reloadWorkspaceFromDisk),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: s.files.length,
              itemBuilder: (_, i) {
                final f = s.files[i];
                final active = f.path == s.activePath;
                return ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  selected: active,
                  selectedTileColor: IdeColors.active,
                  leading: Text(
                    f.lang.extTag,
                    style: TextStyle(fontFamily: 'monospace', fontSize: 10, fontWeight: FontWeight.w700, color: f.lang.color),
                  ),
                  title: Text(
                    f.path,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: active ? IdeColors.text : IdeColors.textDim,
                    ),
                  ),
                  onTap: () {
                    c.openFile(f.path);
                    setState(() => _nav = 0);
                    if (closeOnTap) Navigator.pop(context);
                  },
                  trailing: PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz, size: 16, color: IdeColors.textMuted),
                    color: IdeColors.chrome,
                    onSelected: (v) {
                      if (v == 'rename') _promptRename(f.path);
                      if (v == 'delete') c.deleteFile(f.path);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'rename', child: Text('Rename')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _editorView(IdeState s, IdeController c) {
    final active = s.activeFile;
    final theme = EditorSyntaxTheme.byId(s.editorThemeId);
    final errCount = s.diagnostics.length;

    return Column(
      children: [
        // File tabs
        Container(
          height: 36,
          decoration: const BoxDecoration(
            color: IdeColors.chrome,
            border: Border(bottom: BorderSide(color: IdeColors.border)),
          ),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: s.tabs.length,
            itemBuilder: (_, i) {
              final path = s.tabs[i];
              final sel = path == s.activePath;
              final f = s.files.firstWhere((e) => e.path == path, orElse: () => WorkspaceFile(path: path, content: ''));
              return InkWell(
                onTap: () => c.openFile(path),
                child: Container(
                  padding: const EdgeInsets.only(left: 10, right: 6),
                  decoration: BoxDecoration(
                    color: sel ? IdeColors.bg : IdeColors.chrome,
                    border: Border(
                      right: const BorderSide(color: IdeColors.border),
                      top: BorderSide(color: sel ? IdeColors.accent : Colors.transparent, width: 2),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(color: f.lang.color, shape: BoxShape.circle),
                      ),
                      Text(
                        f.name + (f.dirty ? ' •' : ''),
                        style: TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: sel ? IdeColors.text : IdeColors.textDim),
                      ),
                      const SizedBox(width: 5),
                      GestureDetector(
                        onTap: () => c.closeTab(path),
                        child: const Icon(Icons.close, size: 13, color: IdeColors.textMuted),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (errCount > 0)
          InkWell(
            onTap: () => _showDiagnostics(s.diagnostics, s.lastRunErrors),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              color: IdeColors.errSoft,
              child: Row(
                children: [
                  const Icon(Icons.error_outline, size: 14, color: IdeColors.err),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$errCount issue · ${s.diagnostics.first.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: IdeColors.err),
                    ),
                  ),
                  const Text('Fix AI', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: IdeColors.err)),
                ],
              ),
            ),
          ),
        Expanded(
          child: active == null
              ? Center(
                  child: TextButton.icon(
                    onPressed: _promptNewFile,
                    icon: const Icon(Icons.add),
                    label: const Text('Buat file baru'),
                  ),
                )
              : CodeEditorPane(
                  key: _editorKey,
                  filePath: active.path,
                  content: active.content,
                  fontSize: s.fontSize,
                  wordWrap: s.wordWrap,
                  editorThemeId: s.editorThemeId,
                  diagnostics: s.diagnostics,
                  onChanged: (v) => c.updateContent(active.path, v),
                  onCursorChanged: (pos) {
                    if (mounted && (pos.line != _cursor.line || pos.col != _cursor.col)) {
                      setState(() => _cursor = pos);
                    }
                  },
                ),
        ),
        // Real IDE status bar
        Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: const BoxDecoration(
            color: IdeColors.surface,
            border: Border(top: BorderSide(color: IdeColors.border)),
          ),
          child: Row(
            children: [
              InkWell(
                onTap: () => _showDiagnostics(s.diagnostics, s.lastRunErrors),
                child: Row(
                  children: [
                    Icon(
                      errCount > 0 ? Icons.error_outline : Icons.check_circle_outline,
                      size: 12,
                      color: errCount > 0 ? IdeColors.err : IdeColors.ok,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$errCount',
                      style: TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: errCount > 0 ? IdeColors.err : IdeColors.textDim),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Ln ${_cursor.line}, Col ${_cursor.col}',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: IdeColors.textDim),
              ),
              const Spacer(),
              Text(
                theme.name,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: IdeColors.textMuted),
              ),
              const SizedBox(width: 10),
              Text(
                active?.lang.name ?? 'Text',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: IdeColors.textDim),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _terminalView(IdeState s, IdeController c) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_termScroll.hasClients) _termScroll.jumpTo(_termScroll.position.maxScrollExtent);
    });
    final cwdLabel = s.rootDir.isEmpty
        ? '/'
        : (p.relative(s.cwd, from: s.rootDir) == '.' ? '/' : '/${p.relative(s.cwd, from: s.rootDir)}');
    final failed = s.lastRunExitCode != null && s.lastRunExitCode != 0;

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: const BoxDecoration(color: IdeColors.chrome, border: Border(bottom: BorderSide(color: IdeColors.border))),
          child: Row(
            children: [
              Text(
                s.useRemote ? 'remote' : (s.useCloudRunner ? 'cloud' : 'local'),
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: s.useRemote ? IdeColors.accent : (s.useCloudRunner ? IdeColors.ok : IdeColors.textDim),
                ),
              ),
              const Text('  ', style: TextStyle(fontSize: 11)),
              Expanded(
                child: Text(cwdLabel, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: IdeColors.textDim)),
              ),
              if (s.busy) const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5)),
            ],
          ),
        ),
        if (failed && s.lastRunErrors.isNotEmpty)
          InkWell(
            onTap: () => _openAiDialog(
              initialPrompt: 'Perbaiki error dari output terminal berikut pada file aktif.',
            ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              color: IdeColors.errSoft,
              child: const Row(
                children: [
                  Icon(Icons.auto_fix_high, size: 14, color: IdeColors.err),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Run terakhir error — ketuk untuk kirim error ke AI dan perbaiki otomatis.',
                      style: TextStyle(fontSize: 11.5, color: IdeColors.err),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: Container(
            color: IdeColors.bg,
            child: ListView.builder(
              controller: _termScroll,
              padding: const EdgeInsets.all(10),
              itemCount: s.term.length,
              itemBuilder: (_, i) {
                final l = s.term[i];
                final color = switch (l.kind) {
                  'err' => IdeColors.err,
                  'warn' => IdeColors.warn,
                  'ok' => IdeColors.ok,
                  'sys' => IdeColors.accent,
                  'dim' => IdeColors.textMuted,
                  _ => IdeColors.text,
                };
                return SelectableText(
                  l.text,
                  style: TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.4, color: color),
                );
              },
            ),
          ),
        ),
        Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: const BoxDecoration(color: IdeColors.chrome, border: Border(top: BorderSide(color: IdeColors.border))),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final chip in const ['ls', 'python main.py', 'preview index.html', 'g++ main.cpp', 'clear', 'help'])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
                  child: ActionChip(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    backgroundColor: IdeColors.elevated,
                    side: const BorderSide(color: IdeColors.border),
                    label: Text(chip, style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: IdeColors.textDim)),
                    onPressed: s.busy ? null : () => c.runShellCommand(chip),
                  ),
                ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          decoration: const BoxDecoration(color: IdeColors.chrome, border: Border(top: BorderSide(color: IdeColors.border))),
          child: Row(
            children: [
              IconButton(
                tooltip: 'History up',
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.keyboard_arrow_up, size: 18, color: IdeColors.textDim),
                onPressed: () {
                  if (s.history.isEmpty) return;
                  _histIdx = _histIdx == -1 ? s.history.length - 1 : (_histIdx - 1).clamp(0, s.history.length - 1);
                  _cmdCtrl.text = s.history[_histIdx];
                },
              ),
              Expanded(
                child: TextField(
                  controller: _cmdCtrl,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                  decoration: const InputDecoration(hintText: 'python main.py, preview index.html, ls, help...'),
                  onSubmitted: (v) {
                    _cmdCtrl.clear();
                    _histIdx = -1;
                    c.runShellCommand(v);
                  },
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.send, size: 18, color: IdeColors.accent),
                onPressed: () {
                  final v = _cmdCtrl.text;
                  _cmdCtrl.clear();
                  _histIdx = -1;
                  c.runShellCommand(v);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _settingsView(IdeState s, IdeController c) {
    final preset = AiProviderPreset.byId(s.aiProviderId);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('Editor & Warna Kode', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: IdeColors.textDim)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: IdeColors.chrome,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: IdeColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Tema syntax highlighting', style: TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final th in EditorSyntaxTheme.all)
                    ChoiceChip(
                      selected: s.editorThemeId == th.id,
                      selectedColor: IdeColors.accentSoft,
                      backgroundColor: IdeColors.bg,
                      side: BorderSide(color: s.editorThemeId == th.id ? IdeColors.accent : IdeColors.border),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final col in [th.control, th.keyword, th.function, th.string])
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 3),
                              decoration: BoxDecoration(color: col, shape: BoxShape.circle),
                            ),
                          const SizedBox(width: 4),
                          Text(th.name, style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                      onSelected: (_) => c.setEditorTheme(th.id),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Ukuran font', style: TextStyle(fontSize: 13)),
                  const Spacer(),
                  Text('${s.fontSize.toStringAsFixed(0)} px', style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: IdeColors.textDim)),
                ],
              ),
              Slider(min: 10, max: 22, divisions: 12, value: s.fontSize, onChanged: c.setFontSize),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text('Terminal & Build', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: IdeColors.textDim)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: IdeColors.chrome, borderRadius: BorderRadius.circular(8), border: Border.all(color: IdeColors.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Cloud Runner (Otomatis, tanpa server)', style: TextStyle(fontSize: 13)),
                subtitle: const Text('Jalankan Python, JS, TS, C/C++, Java, Go, Rust, PHP, Ruby, Lua, dll via Wandbox', style: TextStyle(fontSize: 11.5, color: IdeColors.textDim)),
                value: s.useCloudRunner,
                onChanged: c.setUseCloudRunner,
              ),
              const Divider(height: 12, color: IdeColors.border),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Gunakan Remote Build Server', style: TextStyle(fontSize: 13)),
                subtitle: const Text('Kirim compile C++/Flutter/Gradle ke laptop LAN', style: TextStyle(fontSize: 11.5, color: IdeColors.textDim)),
                value: s.useRemote,
                onChanged: c.setUseRemote,
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _remoteCtrl,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      decoration: const InputDecoration(labelText: 'Server URL'),
                      onChanged: c.setRemoteUrl,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(onPressed: c.pingRemote, child: const Text('Ping')),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text('AI Assistant (BYOK)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: IdeColors.textDim)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: IdeColors.chrome, borderRadius: BorderRadius.circular(8), border: Border.all(color: IdeColors.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                value: preset.id,
                dropdownColor: IdeColors.surface,
                decoration: const InputDecoration(labelText: 'Provider'),
                items: AiProviderPreset.all
                    .map((p) => DropdownMenuItem(value: p.id, child: Text(p.name, style: const TextStyle(fontSize: 13))))
                    .toList(),
                onChanged: (id) async {
                  if (id == null) return;
                  final next = AiProviderPreset.byId(id);
                  await c.selectAiProvider(next);
                  _aiModelCtrl.text = next.defaultModel;
                  _aiBaseCtrl.text = next.defaultBaseUrl;
                  _aiKeyCtrl.text = await c.readAiKey(next.id) ?? '';
                  if (mounted) setState(() {});
                },
              ),
              const SizedBox(height: 8),
              SelectableText(
                '${preset.guide}\n${preset.keyUrl}',
                style: const TextStyle(fontSize: 11.5, color: IdeColors.textDim, height: 1.4),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _aiKeyCtrl,
                obscureText: true,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: InputDecoration(labelText: preset.requiresKey ? 'API Key' : 'API Key (opsional)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _aiModelCtrl,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(labelText: 'Model'),
                onChanged: c.setAiModel,
              ),
              if (preset.format == AiApiFormat.openAiCompatible) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _aiBaseCtrl,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(labelText: 'Base URL'),
                  onChanged: c.setAiBaseUrl,
                ),
              ],
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () async {
                  await c.saveAiKey(preset.id, _aiKeyCtrl.text);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('API key disimpan.')));
                  }
                },
                child: const Text('Simpan key'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
