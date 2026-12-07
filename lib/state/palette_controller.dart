import 'dart:convert';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'appearance_controller.dart';

class AppPalette {
  const AppPalette({
    required this.background,
    required this.heading,
    required this.body,
    required this.button,
    required this.accent,
  });

  static const defaults = AppPalette(
    background: Color(0xFFDFECD5),
    heading: Color(0xFF3A5F4B),
    body: Color(0xFF474B4C),
    button: Color(0xFF207F4C),
    accent: Color(0xFFBA2F7B),
  );

  final Color background;
  final Color heading;
  final Color body;
  final Color button;
  final Color accent;

  Map<String, Color> get colors => {
    '底色': background,
    '标题': heading,
    '正文': body,
    '按钮': button,
    '点缀': accent,
  };

  String get source => colors.entries
      .map(
        (entry) =>
            '${entry.key}：#${entry.value.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
      )
      .join('\n');

  factory AppPalette.parse(String source) {
    final values = <String, Color>{};
    for (final line in source.trim().split('\n')) {
      if (line.trim().isEmpty) continue;
      final match = RegExp(
        r'^\s*(底色|标题|正文|按钮|点缀)\s*[:：]\s*[^#\r\n]*#([0-9a-fA-F]{6})\s*$',
      ).firstMatch(line);
      if (match == null || values.containsKey(match.group(1))) {
        throw const FormatException('每行填写一个用途和六位色值，例如：底色：#DFECD5');
      }
      values[match.group(1)!] = Color(
        0xFF000000 | int.parse(match.group(2)!, radix: 16),
      );
    }
    if (values.length != 5) {
      throw const FormatException('请填写底色、标题、正文、按钮、点缀五种颜色。');
    }
    return AppPalette(
      background: values['底色']!,
      heading: values['标题']!,
      body: values['正文']!,
      button: values['按钮']!,
      accent: values['点缀']!,
    );
  }

  FluentThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final text = dark ? Color.lerp(body, Colors.white, 0.85)! : body;
    final title = dark ? Color.lerp(heading, Colors.white, 0.8)! : heading;
    final canvas = dark
        ? Color.lerp(background, const Color(0xFF101613), 0.95)!
        : background;
    final typography = Typography.fromBrightness(color: text);
    return FluentThemeData(
      brightness: brightness,
      accentColor: button.toAccentColor(),
      fontFamily: 'Microsoft YaHei UI',
      scaffoldBackgroundColor: canvas,
      micaBackgroundColor: canvas,
      cardColor: Color.lerp(canvas, Colors.white, dark ? 0.035 : 0.35),
      navigationPaneTheme: NavigationPaneThemeData(
        backgroundColor: canvas,
        highlightColor: dark ? Color.lerp(accent, Colors.white, 0.4) : accent,
        selectedIconColor: WidgetStatePropertyAll(title),
        unselectedIconColor: WidgetStatePropertyAll(text),
        selectedTextStyle: WidgetStatePropertyAll(
          TextStyle(color: title, fontFamily: 'Microsoft YaHei UI'),
        ),
        unselectedTextStyle: WidgetStatePropertyAll(
          TextStyle(color: text, fontFamily: 'Microsoft YaHei UI'),
        ),
      ),
      typography: typography.merge(
        Typography.raw(
          display: typography.display?.copyWith(color: title),
          titleLarge: typography.titleLarge?.copyWith(color: title),
          title: typography.title?.copyWith(color: title),
          subtitle: typography.subtitle?.copyWith(color: title),
        ),
      ),
    );
  }
}

class SavedPalette {
  const SavedPalette({
    required this.name,
    required this.palette,
    required this.savedAt,
  });
  final String name;
  final AppPalette palette;
  final DateTime savedAt;
  String get id => palette.source;

  Map<String, Object> toJson() => {
    'name': name,
    'source': palette.source,
    'savedAt': savedAt.toIso8601String(),
  };

  factory SavedPalette.fromJson(Map<String, dynamic> data) => SavedPalette(
    name: data['name'] as String,
    palette: AppPalette.parse(data['source'] as String),
    savedAt: DateTime.parse(data['savedAt'] as String),
  );
}

class PaletteStore {
  PaletteStore(this.file);
  final File file;
  Future<void> _pending = Future.value();

  Future<AppPalette> load() async {
    try {
      final source = await file.readAsString();
      if (!source.trimLeft().startsWith('{')) return AppPalette.parse(source);
      final data = jsonDecode(source) as Map<String, dynamic>;
      return AppPalette.parse(data['current'] as String);
    } on FileSystemException {
      return AppPalette.defaults;
    } on FormatException {
      return AppPalette.defaults;
    } on TypeError {
      return AppPalette.defaults;
    }
  }

  Future<List<SavedPalette>> loadHistory() async {
    try {
      final source = await file.readAsString();
      if (!source.trimLeft().startsWith('{')) return [];
      final data = jsonDecode(source) as Map<String, dynamic>;
      final history = <SavedPalette>[];
      for (final entry in data['history'] as List) {
        try {
          history.add(SavedPalette.fromJson(entry as Map<String, dynamic>));
        } on FormatException {
          continue;
        } on TypeError {
          continue;
        }
      }
      return history.take(30).toList();
    } on FileSystemException {
      return [];
    } on FormatException {
      return [];
    } on TypeError {
      return [];
    }
  }

  Future<void> save(AppPalette palette, {String? name}) {
    final operation = _pending.catchError((Object _) {}).then((_) async {
      final history = await loadHistory();
      final matching = history
          .where((entry) => entry.id == palette.source)
          .firstOrNull;
      final saved = SavedPalette(
        name: name?.trim().isNotEmpty == true
            ? name!.trim()
            : matching?.name ??
                  '配色 ${DateTime.now().toLocal().toString().substring(0, 16)}',
        palette: palette,
        savedAt: DateTime.now(),
      );
      final updated = [
        saved,
        ...history.where((entry) => entry.id != saved.id),
      ].take(30).toList();
      await _write(palette, updated);
    });
    _pending = operation;
    return operation;
  }

  Future<void> deleteHistory(String id) {
    final operation = _pending.catchError((Object _) {}).then((_) async {
      final current = await load();
      final history = await loadHistory();
      await _write(current, history.where((entry) => entry.id != id).toList());
    });
    _pending = operation;
    return operation;
  }

  Future<void> _write(AppPalette current, List<SavedPalette> history) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'current': current.source,
        'history': history.map((entry) => entry.toJson()).toList(),
      }),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}

final paletteStoreProvider = Provider<PaletteStore>(
  (ref) => PaletteStore(
    File('${ref.read(appearanceStoreProvider).file.parent.path}/palette.txt'),
  ),
);
final initialPaletteProvider = Provider<AppPalette>(
  (ref) => AppPalette.defaults,
);
final paletteProvider = NotifierProvider<PaletteController, AppPalette>(
  PaletteController.new,
);
final initialPaletteHistoryProvider = Provider<List<SavedPalette>>(
  (ref) => const [],
);
final paletteHistoryProvider =
    NotifierProvider<PaletteHistoryController, List<SavedPalette>>(
      PaletteHistoryController.new,
    );

class PaletteHistoryController extends Notifier<List<SavedPalette>> {
  @override
  List<SavedPalette> build() => ref.read(initialPaletteHistoryProvider);
  void replace(List<SavedPalette> history) => state = history;
}

class PaletteController extends Notifier<AppPalette> {
  @override
  AppPalette build() => ref.read(initialPaletteProvider);

  Future<void> apply(AppPalette palette, {String? name}) async {
    final store = ref.read(paletteStoreProvider);
    await store.save(palette, name: name);
    state = palette;
    ref
        .read(paletteHistoryProvider.notifier)
        .replace(await store.loadHistory());
  }

  Future<void> deleteHistory(String id) async {
    final store = ref.read(paletteStoreProvider);
    await store.deleteHistory(id);
    ref
        .read(paletteHistoryProvider.notifier)
        .replace(await store.loadHistory());
  }
}
