import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:port_pilot/state/palette_controller.dart';

void main() {
  test(
    'named palette imports, rejects invalid input and survives reload',
    () async {
      const source =
          '底色：艾背绿 #DFECD5\n标题：马尔斯绿 #3A5F4B\n正文：黄昏灰 #474B4C\n按钮：薄荷绿 #207F4C\n点缀：玫瑰紫 #BA2F7B';
      final palette = AppPalette.parse(source);
      expect(palette.source, AppPalette.defaults.source);
      expect(() => AppPalette.parse('底色：#FFF'), throwsFormatException);
      expect(
        () => AppPalette.parse('$source\n底色：#123456'),
        throwsFormatException,
      );
      expect(
        () => AppPalette.parse(source.replaceAll('点缀', '其他')),
        throwsFormatException,
      );
      final directory = await Directory.systemTemp.createTemp(
        'portpilot-palette-test-',
      );
      final file = File('${directory.path}/palette.txt');
      try {
        final store = PaletteStore(file);
        expect((await store.load()).source, AppPalette.defaults.source);
        final custom = AppPalette.parse(
          source.replaceAll('#DFECD5', '#E5EBDD'),
        );
        await Future.wait([store.save(palette), store.save(custom)]);
        expect((await PaletteStore(file).load()).source, custom.source);
        expect(
          (await store.loadHistory()).map((entry) => entry.palette.source),
          [custom.source, palette.source],
        );
        await store.save(palette, name: '艾背绿');
        final history = await PaletteStore(file).loadHistory();
        expect(history, hasLength(2));
        expect(history.first.name, '艾背绿');
        await store.save(palette);
        expect((await store.loadHistory()).first.name, '艾背绿');
        await file.writeAsString('invalid');
        expect((await store.load()).source, AppPalette.defaults.source);
      } finally {
        if (await file.exists()) await file.delete();
        await directory.delete();
      }
    },
  );

  test(
    'deleting history survives reload without changing current palette',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'portpilot-delete-palette-test-',
      );
      final file = File('${directory.path}/palette.txt');
      try {
        final store = PaletteStore(file);
        final custom = AppPalette.parse(
          AppPalette.defaults.source.replaceAll('#DFECD5', '#EEEEEE'),
        );
        await store.save(AppPalette.defaults, name: '默认');
        await Future.wait([
          store.save(custom, name: '自定义'),
          store.deleteHistory(custom.source),
        ]);
        expect((await PaletteStore(file).load()).source, custom.source);
        expect((await PaletteStore(file).loadHistory()).single.name, '默认');
        await store.deleteHistory(AppPalette.defaults.source);
        expect(await PaletteStore(file).loadHistory(), isEmpty);
        expect((await PaletteStore(file).load()).source, custom.source);
        await store.deleteHistory('missing-id');
        expect(await store.loadHistory(), isEmpty);
        await store.save(custom, name: '重新保存');
        expect((await store.loadHistory()).single.name, '重新保存');
      } finally {
        if (await file.exists()) await file.delete();
        await directory.delete();
      }
    },
  );
}
