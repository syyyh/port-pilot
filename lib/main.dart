import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pages/fluent_dashboard.dart';
import 'state/appearance_controller.dart';
import 'state/palette_controller.dart';
import 'core/app_info.dart';
import 'state/update_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appearance = AppearanceStore();
  final theme = await appearance.load();
  final paletteStore = PaletteStore(
    File('${appearance.file.parent.path}/palette.txt'),
  );
  final palette = await paletteStore.load();
  final history = await paletteStore.loadHistory();
  final updatePreferences = UpdatePreferenceStore();
  final checkOnStartup = await updatePreferences.load();
  runApp(
    ProviderScope(
      overrides: [
        appearanceStoreProvider.overrideWithValue(appearance),
        initialThemeModeProvider.overrideWithValue(theme),
        paletteStoreProvider.overrideWithValue(paletteStore),
        initialPaletteProvider.overrideWithValue(palette),
        initialPaletteHistoryProvider.overrideWithValue(history),
        updatePreferenceStoreProvider.overrideWithValue(updatePreferences),
        initialUpdatePreferenceProvider.overrideWithValue(checkOnStartup),
      ],
      child: const FluentPortPilot(),
    ),
  );
  final readyFile = Platform.environment['PORTPILOT_UPDATE_READY_FILE'];
  if (readyFile != null && readyFile.isNotEmpty) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final temporary = File('$readyFile.tmp');
        await temporary.writeAsString(AppInfo.version, flush: true);
        await temporary.rename(readyFile);
      } on FileSystemException catch (error) {
        debugPrint('Update readiness could not be recorded: $error');
      }
    });
  }
}
