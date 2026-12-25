import 'package:flutter/material.dart';
import '../../core/languages.dart';
import '../../core/theme/ide_theme.dart';
import '../diagnostics/code_diagnostics.dart';
import 'syntax_highlighting_controller.dart';

class CursorPos {
  final int line;
  final int col;
  const CursorPos(this.line, this.col);
}

class CodeEditorPane extends StatefulWidget {
  final String filePath;
  final String content;
  final double fontSize;
  final bool wordWrap;
  final String editorThemeId;
  final List<CodeDiagnostic> diagnostics;
  final ValueChanged<String> onChanged;
  final ValueChanged<CursorPos>? onCursorChanged;

  const CodeEditorPane({
    super.key,
    required this.filePath,
    required this.content,
    required this.fontSize,
    required this.wordWrap,
    required this.editorThemeId,
    required this.diagnostics,
    required this.onChanged,
    this.onCursorChanged,
  });

  @override
  State<CodeEditorPane> createState() => CodeEditorPaneState();
}

class CodeEditorPaneState extends State<CodeEditorPane> {
  late SyntaxHighlightingController _ctrl;
  final UndoHistoryController _undoCtrl = UndoHistoryController();
  final ScrollController _vScroll = ScrollController();
  final FocusNode _focus = FocusNode();
  bool _showFind = false;
  final TextEditingController _findCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();
  int _activeLine = 1;

  static const _keys = [
    '  ', '{', '}', '(', ')', '[', ']', ';', '=', '"', "'", '<', '>', '/', ':', '&', '*', '_', '=>',
  ];

  @override
  void initState() {
    super.initState();
    _ctrl = SyntaxHighlightingController(
      text: widget.content,
      lang: LanguageSpec.detect(widget.filePath),
      theme: EditorSyntaxTheme.byId(widget.editorThemeId),
    )..addListener(_onSelectionChange);
  }

  void _onSelectionChange() {
    final sel = _ctrl.selection;
    if (!sel.isValid || sel.baseOffset < 0) return;
    final offset = sel.baseOffset.clamp(0, _ctrl.text.length);
    final before = _ctrl.text.substring(0, offset);
    final parts = before.split('\n');
    final ln = parts.length;
    final col = parts.last.length + 1;
    if (ln != _activeLine) {
      setState(() => _activeLine = ln);
    }
    widget.onCursorChanged?.call(CursorPos(ln, col));
  }

  @override
  void didUpdateWidget(covariant CodeEditorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editorThemeId != widget.editorThemeId) {
      _ctrl.theme = EditorSyntaxTheme.byId(widget.editorThemeId);
      setState(() {});
    }
    if (oldWidget.filePath != widget.filePath) {
      _ctrl.lang = LanguageSpec.detect(widget.filePath);
      _ctrl.value = TextEditingValue(text: widget.content);
      _activeLine = 1;
    } else if (oldWidget.content != widget.content && widget.content != _ctrl.text) {
      _ctrl.value = TextEditingValue(
        text: widget.content,
        selection: TextSelection.collapsed(offset: widget.content.length),
      );
    }
  }

  void replaceText(String next) {
    _ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    widget.onChanged(next);
    setState(() {});
  }

  void toggleFind() => setState(() => _showFind = !_showFind);
  void undo() => _undoCtrl.undo();
  void redo() => _undoCtrl.redo();

  void _insert(String token) {
    final text = _ctrl.text;
    final sel = _ctrl.selection;
    final start = sel.start >= 0 ? sel.start : text.length;
    final end = sel.end >= 0 ? sel.end : text.length;
    final updated = text.replaceRange(start, end, token);
    _ctrl.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    widget.onChanged(updated);
    setState(() {});
    _focus.requestFocus();
  }

  void _replaceAll() {
    final find = _findCtrl.text;
    if (find.isEmpty) return;
    final updated = _ctrl.text.replaceAll(find, _replaceCtrl.text);
    _ctrl.value = TextEditingValue(text: updated);
    widget.onChanged(updated);
    setState(() {});
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onSelectionChange);
    _ctrl.dispose();
    _undoCtrl.dispose();
    _vScroll.dispose();
    _focus.dispose();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = _ctrl.text.split('\n');
    final errLines = widget.diagnostics.map((d) => d.line).toSet();
    final lineH = widget.fontSize * 1.5;
    final findTerm = _findCtrl.text;
    final matchCount = findTerm.isEmpty ? 0 : findTerm.allMatches(_ctrl.text).length;

    return Column(
      children: [
        if (_showFind)
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            decoration: const BoxDecoration(
              color: IdeColors.chrome,
              border: Border(bottom: BorderSide(color: IdeColors.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _findCtrl,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    decoration: InputDecoration(hintText: 'Find ($matchCount)'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _replaceCtrl,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    decoration: const InputDecoration(hintText: 'Replace'),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: _replaceAll,
                  child: const Text('All', style: TextStyle(fontSize: 12)),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  onPressed: () => setState(() => _showFind = false),
                ),
              ],
            ),
          ),
        Expanded(
          child: Container(
            color: IdeColors.bg,
            child: SingleChildScrollView(
              controller: _vScroll,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Gutter with active-line highlight & error dots
                  Container(
                    width: 48,
                    padding: const EdgeInsets.only(top: 10, bottom: 140),
                    color: IdeColors.chrome,
                    child: Column(
                      children: List.generate(lines.length, (idx) {
                        final num = idx + 1;
                        final hasErr = errLines.contains(num);
                        final isCurrent = num == _activeLine;
                        return Container(
                          height: lineH,
                          padding: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: hasErr
                                ? IdeColors.errSoft
                                : (isCurrent ? IdeColors.activeLine : Colors.transparent),
                            border: Border(
                              left: BorderSide(
                                color: hasErr
                                    ? IdeColors.err
                                    : (isCurrent ? IdeColors.accent : Colors.transparent),
                                width: 2,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                '$num',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: widget.fontSize - 1.5,
                                  fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                                  color: hasErr
                                      ? IdeColors.err
                                      : (isCurrent ? IdeColors.text : IdeColors.textMuted),
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ),
                  ),
                  const VerticalDivider(width: 1, thickness: 1, color: IdeColors.border),
                  Expanded(
                    child: widget.wordWrap
                        ? _textField()
                        : SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minWidth: 960),
                              child: _textField(),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Keyboard coding accessory bar
        Container(
          height: 38,
          decoration: const BoxDecoration(
            color: IdeColors.chrome,
            border: Border(top: BorderSide(color: IdeColors.border)),
          ),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            itemCount: _keys.length,
            itemBuilder: (_, i) {
              final tok = _keys[i];
              return Padding(
                padding: const EdgeInsets.only(right: 5),
                child: InkWell(
                  onTap: () => _insert(tok),
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: IdeColors.elevated,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: IdeColors.border),
                    ),
                    child: Text(
                      tok == '  ' ? 'TAB' : tok,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: IdeColors.text,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _textField() {
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 16, top: 10, bottom: 140),
      child: TextField(
        controller: _ctrl,
        undoController: _undoCtrl,
        focusNode: _focus,
        maxLines: null,
        keyboardType: TextInputType.multiline,
        autocorrect: false,
        enableSuggestions: false,
        cursorColor: IdeColors.accent,
        cursorWidth: 2,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: widget.fontSize,
          color: IdeColors.text,
          height: 1.5,
        ),
        decoration: const InputDecoration(
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          contentPadding: EdgeInsets.zero,
          isDense: true,
        ),
        onChanged: (v) {
          widget.onChanged(v);
          setState(() {});
        },
      ),
    );
  }
}
