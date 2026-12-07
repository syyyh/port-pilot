import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pages/fluent_dashboard.dart';
import 'state/appearance_controller.dart';
import 'state/palette_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appearance = AppearanceStore();
  final theme = await appearance.load();
  final paletteStore = PaletteStore(
    File('${appearance.file.parent.path}/palette.txt'),
  );
  final palette = await paletteStore.load();
  final history = await paletteStore.loadHistory();
  runApp(
    ProviderScope(
      overrides: [
        appearanceStoreProvider.overrideWithValue(appearance),
        initialThemeModeProvider.overrideWithValue(theme),
        paletteStoreProvider.overrideWithValue(paletteStore),
        initialPaletteProvider.overrideWithValue(palette),
        initialPaletteHistoryProvider.overrideWithValue(history),
      ],
      child: const FluentPortPilot(),
    ),
  );
}
