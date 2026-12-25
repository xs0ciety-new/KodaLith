import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/ide_theme.dart';
import 'ui/kodalith_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: KodaLithApp()));
}

class KodaLithApp extends StatelessWidget {
  const KodaLithApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KodaLith',
      debugShowCheckedModeBanner: false,
      theme: IdeTheme.dark(),
      home: const KodaLithShell(),
    );
  }
}
