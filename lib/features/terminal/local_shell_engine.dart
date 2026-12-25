import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../core/path_guard.dart';

class ShellOutput {
  final int exitCode;
  final String cwd;
  final bool filesChanged;

  const ShellOutput({
    required this.exitCode,
    required this.cwd,
    this.filesChanged = false,
  });
}

/// Works reliably on unprivileged Android devices where /bin/sh lacks CLI tools.
/// Handles workspace POSIX commands natively via dart:io, then falls back to
/// OS shell (or explains honestly if a compiler like g++/flutter isn't on device).
class LocalShellEngine {
  static const Set<String> _builtins = {
    'help', 'pwd', 'cd', 'ls', 'll', 'dir', 'cat', 'type', 'touch', 'mkdir',
    'rm', 'del', 'cp', 'mv', 'echo', 'wc', 'head', 'tail', 'grep',
    'find', 'date', 'whoami', 'uname', 'clear', 'cls',
  };

  static const Set<String> _externalCompilers = {
    'g++', 'gcc', 'clang++', 'clang', 'python3', 'python',
    'node', 'npm', 'npx', 'dart', 'flutter', 'gradle', 'gradlew',
    'javac', 'java', 'kotlinc', 'rustc', 'cargo', 'go', 'php', 'ruby', 'git',
  };

  Future<ShellOutput> run({
    required String rawCommand,
    required String workspaceRoot,
    required String currentDir,
    required void Function(String line, String kind) onLog,
    required VoidCallback onClear,
  }) async {
    final cmdLine = rawCommand.trim();
    if (cmdLine.isEmpty) return ShellOutput(exitCode: 0, cwd: currentDir);

    // Handle echo text > file  or  echo text >> file
    final redirMatch = RegExp(r'^echo\s+(.*?)\s*(>>|>)\s*(\S+)$').firstMatch(cmdLine);
    if (redirMatch != null) {
      final rawText = _unquote(redirMatch.group(1) ?? '');
      final append = redirMatch.group(2) == '>>';
      final targetArg = redirMatch.group(3)!;
      try {
        final full = _resolveInWorkspace(workspaceRoot, currentDir, targetArg);
        final file = File(full);
        await file.parent.create(recursive: true);
        if (append && await file.exists()) {
          await file.writeAsString('$rawText\n', mode: FileMode.append);
        } else {
          await file.writeAsString('$rawText\n');
        }
        return ShellOutput(exitCode: 0, cwd: currentDir, filesChanged: true);
      } catch (e) {
        onLog('echo: $e', 'err');
        return ShellOutput(exitCode: 1, cwd: currentDir);
      }
    }

    final args = _tokenize(cmdLine);
    if (args.isEmpty) return ShellOutput(exitCode: 0, cwd: currentDir);
    final cmd = args.first;
    final rest = args.sublist(1);

    if (cmd == 'clear' || cmd == 'cls') {
      onClear();
      return ShellOutput(exitCode: 0, cwd: currentDir);
    }

    if (_builtins.contains(cmd)) {
      return _runBuiltin(cmd, rest, workspaceRoot, currentDir, onLog);
    }

    // Try real OS shell (works on Desktop, Termux-enabled Android, and basic Android toybox)
    if (kIsWeb) {
      onLog('Shell sistem tidak tersedia di web.', 'err');
      return ShellOutput(exitCode: 1, cwd: currentDir);
    }

    try {
      final shell = Platform.isWindows
          ? 'cmd'
          : (Platform.isAndroid ? '/system/bin/sh' : '/bin/sh');
      final shellArgs = Platform.isWindows ? ['/c', cmdLine] : ['-c', cmdLine];

      final proc = await Process.start(
        shell,
        shellArgs,
        workingDirectory: currentDir.isEmpty ? null : currentDir,
      );

      final outSub = proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) => onLog(l, 'out'));
      final errSub = proc.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((l) => onLog(l, 'err'));
      final code = await proc.exitCode.timeout(const Duration(seconds: 60));
      await outSub.cancel();
      await errSub.cancel();

      if (code == 127 && _externalCompilers.contains(cmd)) {
        onLog(
          'Toolchain "$cmd" belum terpasang di HP ini. '
          'Buka Settings -> Build Environment -> Remote Server untuk compile lewat laptop/server.',
          'warn',
        );
      }
      return ShellOutput(exitCode: code, cwd: currentDir, filesChanged: true);
    } catch (e) {
      if (_externalCompilers.contains(cmd)) {
        onLog(
          'Toolchain "$cmd" tidak tersedia di sandbox Android. '
          'Pakai mode Remote Server (server/kodalith_server.py di laptop) untuk menjalankan $cmd.',
          'warn',
        );
      } else {
        onLog('$cmd: tidak bisa dijalankan ($e)', 'err');
      }
      return ShellOutput(exitCode: 127, cwd: currentDir);
    }
  }

  Future<ShellOutput> _runBuiltin(
    String cmd,
    List<String> args,
    String root,
    String cwd,
    void Function(String, String) onLog,
  ) async {
    try {
      switch (cmd) {
        case 'help':
          onLog('File & shell (offline di Android):', 'sys');
          onLog('  ls/dir, ll, pwd, cd <dir>, cat/type <file>, touch <file>, mkdir <dir>', 'out');
          onLog('  rm/del <path>, cp <src> <dst>, mv <src> <dst>, echo <teks> [>|>> file]', 'out');
          onLog('  grep <teks> <file>, find, wc <file>, head <file>, tail <file>, clear/cls', 'out');
          onLog('HTML Live Preview (100% offline):', 'sys');
          onLog('  preview <file.html>  (atau klik tombol Run di editor HTML)', 'out');
          onLog('Jalankan kode (otomatis via Cloud Runner / Remote Server):', 'sys');
          onLog('  python <file.py> | python -c "print(1+2)"', 'out');
          onLog('  node <file.js>   | node -e "console.log(123)"', 'out');
          onLog('  g++ <file.cpp> | gcc <file.c> | java <file.java> | go run <file.go>', 'out');
          onLog('  rustc | php | ruby | lua | perl | swift | ts | bash | sqlite3', 'out');
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'pwd':
          final rel = p.relative(cwd, from: root);
          onLog(rel == '.' ? '/' : '/$rel', 'out');
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'cd':
          final target = args.isEmpty ? '' : args.first;
          final next = target.isEmpty || target == '/' || target == '~'
              ? root
              : _resolveInWorkspace(root, cwd, target);
          if (!await Directory(next).exists()) {
            onLog('cd: folder tidak ada: $target', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          return ShellOutput(exitCode: 0, cwd: next);

        case 'ls':
        case 'll':
        case 'dir':
          final target = args.where((a) => !a.startsWith('-')).isEmpty
              ? cwd
              : _resolveInWorkspace(root, cwd, args.firstWhere((a) => !a.startsWith('-')));
          final dir = Directory(target);
          if (!await dir.exists()) {
            onLog('ls: tidak ditemukan: $target', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          final entries = await dir.list().toList()
            ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
          if (entries.isEmpty) {
            onLog('(kosong)', 'dim');
          } else {
            for (final e in entries) {
              final name = p.basename(e.path);
              final isDir = e is Directory;
              if (cmd == 'll' && !isDir) {
                final stat = await e.stat();
                onLog('${stat.size.toString().padLeft(7)}  $name', 'out');
              } else {
                onLog(isDir ? '$name/' : name, isDir ? 'sys' : 'out');
              }
            }
          }
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'cat':
        case 'type':
          if (args.isEmpty) {
            onLog('usage: cat <file>', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          final full = _resolveInWorkspace(root, cwd, args.first);
          final file = File(full);
          if (!await file.exists()) {
            onLog('cat: file tidak ada: ${args.first}', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          for (final l in (await file.readAsString()).split('\n')) {
            onLog(l, 'out');
          }
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'touch':
          if (args.isEmpty) {
            onLog('usage: touch <file>', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          final full = _resolveInWorkspace(root, cwd, args.first);
          final f = File(full);
          await f.parent.create(recursive: true);
          if (!await f.exists()) await f.writeAsString('');
          return ShellOutput(exitCode: 0, cwd: cwd, filesChanged: true);

        case 'mkdir':
          final names = args.where((a) => !a.startsWith('-')).toList();
          if (names.isEmpty) {
            onLog('usage: mkdir <folder>', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          for (final n in names) {
            await Directory(_resolveInWorkspace(root, cwd, n)).create(recursive: true);
          }
          return ShellOutput(exitCode: 0, cwd: cwd, filesChanged: true);

        case 'rm':
        case 'del':
          final targets = args.where((a) => !a.startsWith('-')).toList();
          if (targets.isEmpty) {
            onLog('usage: rm <file_or_dir>', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          for (final t in targets) {
            final full = _resolveInWorkspace(root, cwd, t);
            if (FileSystemEntity.isDirectorySync(full)) {
              await Directory(full).delete(recursive: true);
            } else if (FileSystemEntity.isFileSync(full)) {
              await File(full).delete();
            } else {
              onLog('rm: tidak ditemukan: $t', 'err');
            }
          }
          return ShellOutput(exitCode: 0, cwd: cwd, filesChanged: true);

        case 'cp':
          if (args.length < 2) {
            onLog('usage: cp <src> <dst>', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          final src = _resolveInWorkspace(root, cwd, args[0]);
          final dst = _resolveInWorkspace(root, cwd, args[1]);
          await File(dst).parent.create(recursive: true);
          await File(src).copy(dst);
          return ShellOutput(exitCode: 0, cwd: cwd, filesChanged: true);

        case 'mv':
          if (args.length < 2) {
            onLog('usage: mv <src> <dst>', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          final src = _resolveInWorkspace(root, cwd, args[0]);
          final dst = _resolveInWorkspace(root, cwd, args[1]);
          await File(dst).parent.create(recursive: true);
          await File(src).rename(dst);
          return ShellOutput(exitCode: 0, cwd: cwd, filesChanged: true);

        case 'echo':
          onLog(args.map(_unquote).join(' '), 'out');
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'wc':
          if (args.isEmpty) {
            onLog('usage: wc <file>', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          final full = _resolveInWorkspace(root, cwd, args.first);
          final text = await File(full).readAsString();
          final lines = text.isEmpty ? 0 : text.split('\n').length;
          final words = text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;
          onLog('$lines lines  $words words  ${text.length} chars  ${args.first}', 'out');
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'head':
        case 'tail':
          if (args.isEmpty) {
            onLog('usage: $cmd <file>', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          final full = _resolveInWorkspace(root, cwd, args.last);
          final lines = (await File(full).readAsString()).split('\n');
          final slice = cmd == 'head'
              ? lines.take(10)
              : lines.skip(lines.length > 10 ? lines.length - 10 : 0);
          for (final l in slice) {
            onLog(l, 'out');
          }
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'grep':
          if (args.length < 2) {
            onLog('usage: grep <text> <file>', 'err');
            return ShellOutput(exitCode: 1, cwd: cwd);
          }
          final needle = _unquote(args[0]);
          final full = _resolveInWorkspace(root, cwd, args[1]);
          final lines = (await File(full).readAsString()).split('\n');
          for (int i = 0; i < lines.length; i++) {
            if (lines[i].contains(needle)) {
              onLog('${i + 1}: ${lines[i]}', 'out');
            }
          }
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'find':
          final dir = Directory(cwd);
          await for (final entity in dir.list(recursive: true)) {
            onLog(p.relative(entity.path, from: cwd), 'out');
          }
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'date':
          onLog(DateTime.now().toString(), 'out');
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'whoami':
          onLog('kodalith', 'out');
          return ShellOutput(exitCode: 0, cwd: cwd);

        case 'uname':
          onLog('${Platform.operatingSystem} (${Platform.operatingSystemVersion})', 'out');
          return ShellOutput(exitCode: 0, cwd: cwd);

        default:
          return ShellOutput(exitCode: 127, cwd: cwd);
      }
    } catch (e) {
      onLog('$cmd: $e', 'err');
      return ShellOutput(exitCode: 1, cwd: cwd);
    }
  }

  String _resolveInWorkspace(String root, String cwd, String input) {
    final joined = input.startsWith('/') ? p.join(root, input.substring(1)) : p.join(cwd, input);
    final rel = p.relative(p.canonicalize(joined), from: p.canonicalize(root));
    if (rel == '.' || rel.isEmpty) return p.canonicalize(root);
    return PathGuard.resolveSafe(root, rel);
  }

  String _unquote(String s) {
    if (s.length >= 2 &&
        ((s.startsWith('"') && s.endsWith('"')) || (s.startsWith("'") && s.endsWith("'")))) {
      return s.substring(1, s.length - 1);
    }
    return s;
  }

  List<String> _tokenize(String input) {
    final re = RegExp(r'''"[^"]*"|'[^']*'|\S+''');
    return re.allMatches(input).map((m) => m.group(0)!).toList();
  }
}
