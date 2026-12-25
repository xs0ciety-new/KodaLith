import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/theme/ide_theme.dart';

class DevToolsScreen extends StatefulWidget {
  const DevToolsScreen({super.key});

  @override
  State<DevToolsScreen> createState() => _DevToolsScreenState();
}

class _DevToolsScreenState extends State<DevToolsScreen> {
  final _input = TextEditingController();
  final _pattern = TextEditingController(text: r'\b\w+\b');
  final _url = TextEditingController(text: 'https://httpbin.org/get');
  int _tool = 0;
  String _out = '';

  @override
  void dispose() {
    _input.dispose();
    _pattern.dispose();
    _url.dispose();
    super.dispose();
  }

  void _run() async {
    try {
      switch (_tool) {
        case 0:
          _out = const JsonEncoder.withIndent('  ').convert(jsonDecode(_input.text));
          break;
        case 1:
          final matches = RegExp(_pattern.text).allMatches(_input.text).map((m) => m.group(0)).toList();
          _out = '${matches.length} match:\n${matches.join("\n")}';
          break;
        case 2:
          _out = base64Encode(utf8.encode(_input.text));
          break;
        case 3:
          _out = utf8.decode(base64Decode(_input.text.trim()));
          break;
        case 4:
          final b = utf8.encode(_input.text);
          _out = 'SHA-256: ${sha256.convert(b)}\nSHA-1:   ${sha1.convert(b)}\nMD5:     ${md5.convert(b)}';
          break;
        case 5:
          _out = Uri.encodeComponent(_input.text);
          break;
        case 6:
          final sw = Stopwatch()..start();
          final res = await http.get(Uri.parse(_url.text.trim())).timeout(const Duration(seconds: 15));
          sw.stop();
          _out = 'HTTP ${res.statusCode} (${sw.elapsedMilliseconds}ms)\n\n${res.body}';
          break;
      }
    } catch (e) {
      _out = 'Error: $e';
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    const names = ['JSON', 'Regex', 'B64 Enc', 'B64 Dec', 'Hash', 'URL Enc', 'HTTP GET'];
    return Column(
      children: [
        Container(
          height: 38,
          decoration: const BoxDecoration(
            color: IdeColors.chrome,
            border: Border(bottom: BorderSide(color: IdeColors.border)),
          ),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            itemCount: names.length,
            itemBuilder: (_, i) {
              final sel = _tool == i;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  onTap: () => setState(() => _tool = i),
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: sel ? IdeColors.accent : IdeColors.surface,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(names[i], style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                if (_tool == 1) ...[
                  TextField(controller: _pattern, style: const TextStyle(fontFamily: 'monospace', fontSize: 12), decoration: const InputDecoration(hintText: 'Regex pattern')),
                  const SizedBox(height: 8),
                ],
                if (_tool == 6)
                  TextField(controller: _url, style: const TextStyle(fontFamily: 'monospace', fontSize: 12), decoration: const InputDecoration(hintText: 'https://...'))
                else
                  TextField(controller: _input, maxLines: 5, style: const TextStyle(fontFamily: 'monospace', fontSize: 12), decoration: const InputDecoration(hintText: 'Input')),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
                    onPressed: _run,
                    child: Text('Run ${names[_tool]}'),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: IdeColors.chrome,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: IdeColors.border),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(_out, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
