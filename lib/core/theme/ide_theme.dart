import 'package:flutter/material.dart';

class IdeColors {
  static const Color bg = Color(0xFF0C0F14);
  static const Color chrome = Color(0xFF12161D);
  static const Color surface = Color(0xFF171C24);
  static const Color elevated = Color(0xFF1B222D);
  static const Color active = Color(0xFF202836);
  static const Color activeLine = Color(0xFF151B25);
  static const Color border = Color(0xFF262E3B);

  static const Color text = Color(0xFFE3E8F0);
  static const Color textDim = Color(0xFF939FB2);
  static const Color textMuted = Color(0xFF5F6A7D);

  static const Color accent = Color(0xFF4C8DFF);
  static const Color accentSoft = Color(0x1F4C8DFF);
  static const Color ok = Color(0xFF34D399);
  static const Color okSoft = Color(0x1F34D399);
  static const Color warn = Color(0xFFFBBF24);
  static const Color err = Color(0xFFF87171);
  static const Color errSoft = Color(0x26F87171);
}

class EditorSyntaxTheme {
  final String id;
  final String name;
  final Color comment;
  final Color string;
  final Color keyword;
  final Color control;
  final Color type;
  final Color function;
  final Color number;
  final Color tag;
  final Color attr;
  final Color punct;
  final Color variable;

  const EditorSyntaxTheme({
    required this.id,
    required this.name,
    required this.comment,
    required this.string,
    required this.keyword,
    required this.control,
    required this.type,
    required this.function,
    required this.number,
    required this.tag,
    required this.attr,
    required this.punct,
    required this.variable,
  });

  static const EditorSyntaxTheme vsCodeDark = EditorSyntaxTheme(
    id: 'vscode',
    name: 'VS Code Dark+',
    comment: Color(0xFF6A9955),
    string: Color(0xFFCE9178),
    keyword: Color(0xFF569CD6),
    control: Color(0xFFC586C0),
    type: Color(0xFF4EC9B0),
    function: Color(0xFFDCDCAA),
    number: Color(0xFFB5CEA8),
    tag: Color(0xFF569CD6),
    attr: Color(0xFF9CDCFE),
    punct: Color(0xFF808080),
    variable: Color(0xFF9CDCFE),
  );

  static const EditorSyntaxTheme oneDark = EditorSyntaxTheme(
    id: 'onedark',
    name: 'One Dark Pro',
    comment: Color(0xFF7F848E),
    string: Color(0xFF98C379),
    keyword: Color(0xFFC678DD),
    control: Color(0xFFC678DD),
    type: Color(0xFFE5C07B),
    function: Color(0xFF61AFEF),
    number: Color(0xFFD19A66),
    tag: Color(0xFFE06C75),
    attr: Color(0xFFD19A66),
    punct: Color(0xFF7F848E),
    variable: Color(0xFFE06C75),
  );

  static const EditorSyntaxTheme tokyoNight = EditorSyntaxTheme(
    id: 'tokyo',
    name: 'Tokyo Night',
    comment: Color(0xFF565F89),
    string: Color(0xFF9ECE6A),
    keyword: Color(0xFF7AA2F7),
    control: Color(0xFFBB9AF7),
    type: Color(0xFF2AC3DE),
    function: Color(0xFF7DCFFF),
    number: Color(0xFFFF9E64),
    tag: Color(0xFFF7768E),
    attr: Color(0xFFE0AF68),
    punct: Color(0xFF89DDFF),
    variable: Color(0xFFC0CAF5),
  );

  static const List<EditorSyntaxTheme> all = [vsCodeDark, oneDark, tokyoNight];

  static EditorSyntaxTheme byId(String id) =>
      all.firstWhere((t) => t.id == id, orElse: () => vsCodeDark);
}

class IdeTheme {
  static ThemeData dark() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: IdeColors.bg,
      canvasColor: IdeColors.chrome,
      dividerColor: IdeColors.border,
      colorScheme: const ColorScheme.dark(
        primary: IdeColors.accent,
        onPrimary: Colors.white,
        secondary: IdeColors.accent,
        surface: IdeColors.chrome,
        error: IdeColors.err,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: IdeColors.chrome,
        foregroundColor: IdeColors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 48,
        titleSpacing: 8,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: IdeColors.chrome,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(10)),
          side: BorderSide(color: IdeColors.border),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: IdeColors.elevated,
        contentTextStyle: TextStyle(color: IdeColors.text, fontSize: 12.5),
        behavior: SnackBarBehavior.floating,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: IdeColors.bg,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: IdeColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: IdeColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: IdeColors.accent, width: 1.3),
        ),
        hintStyle: TextStyle(color: IdeColors.textMuted, fontSize: 12.5),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: IdeColors.text,
        displayColor: IdeColors.text,
      ),
    );
  }
}
