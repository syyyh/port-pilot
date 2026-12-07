import 'dart:io';

import 'package:flutter/services.dart';

Future<void> loadDesktopFonts() async {
  if (!Platform.isWindows) return;
  final windows = Platform.environment['WINDIR'] ?? r'C:\Windows';
  final fonts = {
    'Microsoft YaHei UI': ['msyh.ttc', 'msyhbd.ttc'],
    'Segoe UI': ['segoeui.ttf', 'seguisb.ttf'],
    'Consolas': ['consola.ttf', 'consolab.ttf'],
  };
  for (final entry in fonts.entries) {
    final loader = FontLoader(entry.key);
    for (final filename in entry.value) {
      final file = File('$windows/Fonts/$filename');
      if (await file.exists()) {
        loader.addFont(
          file.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
        );
      }
    }
    await loader.load();
  }
}
