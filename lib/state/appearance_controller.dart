import 'dart:convert';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AppearanceStore {
  AppearanceStore({File? file})
    : file =
          file ??
          File(
            '${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}/PortPilot/appearance.json',
          );
  final File file;
  Future<void> _pending = Future.value();

  Future<ThemeMode> load() async {
    try {
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return ThemeMode.values.firstWhere(
        (mode) => mode.name == data['theme'],
        orElse: () => ThemeMode.system,
      );
    } on FileSystemException {
      return ThemeMode.system;
    } on FormatException {
      return ThemeMode.system;
    } on TypeError {
      return ThemeMode.system;
    }
  }

  Future<void> save(ThemeMode mode) {
    final operation = _pending.catchError((Object _) {}).then((_) async {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({'theme': mode.name}), flush: true);
    });
    _pending = operation;
    return operation;
  }
}

final appearanceStoreProvider = Provider<AppearanceStore>(
  (ref) => AppearanceStore(),
);
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.system);
final appearanceProvider = NotifierProvider<AppearanceController, ThemeMode>(
  AppearanceController.new,
);

class AppearanceController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.read(initialThemeModeProvider);

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    await ref.read(appearanceStoreProvider).save(mode);
  }
}
