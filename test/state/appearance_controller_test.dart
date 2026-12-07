import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:port_pilot/state/appearance_controller.dart';

void main() {
  test(
    'theme preference survives store reload and serializes rapid changes',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'portpilot-theme-test-',
      );
      final file = File('${directory.path}/appearance.json');
      try {
        final store = AppearanceStore(file: file);
        expect(await store.load(), ThemeMode.system);
        await store.save(ThemeMode.dark);
        expect(await AppearanceStore(file: file).load(), ThemeMode.dark);
        await Future.wait([
          store.save(ThemeMode.light),
          store.save(ThemeMode.dark),
          store.save(ThemeMode.system),
        ]);
        expect(await store.load(), ThemeMode.system);
        await file.writeAsString('invalid json');
        expect(await store.load(), ThemeMode.system);
        await file.writeAsString('[]');
        expect(await store.load(), ThemeMode.system);
      } finally {
        if (await file.exists()) await file.delete();
        await directory.delete();
      }
    },
  );
}
