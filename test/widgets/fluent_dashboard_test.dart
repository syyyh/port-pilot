import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:port_pilot/models/port_service.dart';
import 'package:port_pilot/pages/fluent_dashboard.dart';
import 'package:port_pilot/services/firewall_manager.dart';
import 'package:port_pilot/services/browser_launcher.dart';
import 'package:port_pilot/services/process_controller.dart';
import 'package:port_pilot/services/port_scanner.dart';
import 'package:port_pilot/state/dashboard_controller.dart';
import 'package:port_pilot/state/appearance_controller.dart';
import 'package:port_pilot/state/palette_controller.dart';

import '../support/test_fonts.dart';

class _Scanner extends PortScanner {
  _Scanner({this.empty = false});
  final bool empty;
  int calls = 0;

  @override
  Future<List<PortService>> scan({
    Duration timeout = PortScanner.scanTimeout,
  }) async {
    calls++;
    if (empty) return [];
    return [
      for (final port in [3000, 4173, 8000, 8080, 9229])
        PortService(
          addresses: const ['127.0.0.1'],
          port: port,
          pid: port + 1000,
          processName: port < 5000 ? 'node.exe' : 'python.exe',
          commandLine: 'node C:/workspace/development/server.js --port=$port',
          lastChecked: DateTime(2026, 12, 7),
        ),
    ];
  }
}

class _Firewall extends FirewallManager {
  @override
  Future<FirewallPortStatus> inspect(int port) async =>
      FirewallPortStatus(port: port, rules: [], lanAddresses: []);
}

class _MemoryAppearanceStore extends AppearanceStore {
  ThemeMode mode = ThemeMode.system;
  @override
  Future<void> save(ThemeMode value) async {
    mode = value;
  }
}

class _Browser extends BrowserLauncher {
  List<Uri> opened = [];
  final List<Uri> previews = [];
  @override
  Future<PreviewLaunchResult> openAppWindow(Uri url) async {
    previews.add(url);
    return PreviewLaunchResult.appWindow;
  }

  @override
  Future<void> openSystem(Uri url) async {
    opened.add(url);
  }

  @override
  Future<void> openAllInNewWindow(Iterable<Uri> urls) async {
    opened = urls.toList();
  }
}

class _Processes extends ProcessController {
  final List<int> terminated = [];
  @override
  Future<void> terminatePid(int pid) async {
    terminated.add(pid);
  }
}

class _MemoryPaletteStore extends PaletteStore {
  _MemoryPaletteStore() : super(AppearanceStore().file);
  AppPalette? saved;
  List<SavedPalette> history = [];
  @override
  Future<void> save(AppPalette palette, {String? name}) async {
    saved = palette;
    history = [
      SavedPalette(
        name: name ?? '测试配色',
        palette: palette,
        savedAt: DateTime(2026, 12, 7),
      ),
      ...history.where((entry) => entry.id != palette.source),
    ];
  }

  @override
  Future<List<SavedPalette>> loadHistory() async => history;
  @override
  Future<void> deleteHistory(String id) async {
    history = history.where((entry) => entry.id != id).toList();
  }
}

Future<ProviderContainer> mount(
  WidgetTester tester, {
  bool empty = false,
  double textScale = 1,
  ThemeMode themeMode = ThemeMode.light,
}) async {
  final container = ProviderContainer(
    overrides: [
      appearanceStoreProvider.overrideWithValue(_MemoryAppearanceStore()),
      paletteStoreProvider.overrideWithValue(_MemoryPaletteStore()),
      browserLauncherProvider.overrideWithValue(_Browser()),
      processControllerProvider.overrideWithValue(_Processes()),
      initialThemeModeProvider.overrideWithValue(themeMode),
      portScannerProvider.overrideWithValue(_Scanner(empty: empty)),
      firewallManagerProvider.overrideWithValue(_Firewall()),
      dashboardClockProvider.overrideWithValue(
        () => DateTime(2026, 12, 7, 12, 30),
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: textScale == 1
          ? const FluentPortPilot()
          : FluentApp(
              debugShowCheckedModeBanner: false,
              theme: AppPalette.defaults.theme(Brightness.light),
              darkTheme: AppPalette.defaults.theme(Brightness.dark),
              themeMode: themeMode,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
              home: const FluentDashboard(),
            ),
    ),
  );
  await tester.pumpAndSettle();
  container.read(dashboardProvider.notifier).setAutoRefresh(false);
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUpAll(() async {
    await loadDesktopFonts();
    final loader = FontLoader('packages/fluent_ui/FluentIcons');
    loader.addFont(rootBundle.load('packages/fluent_ui/fonts/FluentIcons.ttf'));
    await loader.load();
    final symbols = FontLoader('packages/fluent_ui/SegoeIcons');
    symbols.addFont(rootBundle.load('packages/fluent_ui/fonts/SegoeIcons.ttf'));
    await symbols.load();
  });

  for (final scenario in [
    (name: '1080p-100', physical: const Size(1920, 1080), dpr: 1.0),
    (name: '2k-100', physical: const Size(2560, 1440), dpr: 1.0),
    (name: '2k-125', physical: const Size(2560, 1440), dpr: 1.25),
    (name: '2k-150', physical: const Size(2560, 1440), dpr: 1.5),
    (name: 'minimum', physical: const Size(980, 700), dpr: 1.0),
  ]) {
    testWidgets(
      'Fluent layout ${scenario.name} supports all pages and details',
      (tester) async {
        tester.view.physicalSize = scenario.physical;
        tester.view.devicePixelRatio = scenario.dpr;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = await mount(tester);
        final controller = container.read(dashboardProvider.notifier);
        expect(tester.takeException(), isNull);
        final workspace = find.byKey(const ValueKey('fluent-workspace'));
        expect(tester.getSize(workspace).width, lessThanOrEqualTo(1440));
        if (scenario.name == '2k-150') {
          await expectLater(
            find.byType(NavigationView),
            matchesGoldenFile('goldens/fluent_2k_150.png'),
          );
        }
        controller.selectService(
          container.read(dashboardProvider).services.first,
        );
        await tester.pumpAndSettle();
        expect(find.text('服务详情'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(container.read(dashboardProvider).selectedServiceId, isNull);
        for (final section in [
          DashboardSection.projects,
          DashboardSection.settings,
        ]) {
          controller.setSection(section);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );
  }

  testWidgets(
    'empty overview stays compact and supports native project validation',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(tester, empty: true);
      expect(
        tester.getSize(find.byKey(const ValueKey('overview-services'))).height,
        lessThan(240),
      );
      await expectLater(
        find.byType(NavigationView),
        matchesGoldenFile('goldens/fluent_empty.png'),
      );
      await tester.tap(find.widgetWithText(FilledButton, '添加项目').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.textContaining('请填写名称'), findsOneWidget);
      await tester.enterText(find.byType(TextBox).at(1), '本地 API');
      await tester.enterText(find.byType(TextBox).at(2), 'C:/workspace/api');
      await tester.enterText(find.byType(TextBox).at(3), 'python app.py');
      await tester.enterText(find.byType(TextBox).at(4), '8000');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(container.read(dashboardProvider).projects.single.name, '本地 API');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  testWidgets(
    'native search, selection and refresh controls share controller state',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(tester);
      await tester.tap(find.byKey(const ValueKey('auto-refresh-toolbar')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(container.read(dashboardProvider).autoRefresh, isTrue);
      expect(find.text('自动刷新已开启'), findsOneWidget);
      await tester.enterText(find.byType(TextBox).first, '4173');
      await tester.pumpAndSettle();
      expect(container.read(dashboardProvider).section, DashboardSection.all);
      expect(container.read(dashboardProvider).filteredServices, hasLength(1));
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(
        container.read(dashboardProvider).selectedServiceIds,
        hasLength(1),
      );
      await tester.tap(find.widgetWithText(Button, '停止').first);
      await tester.pumpAndSettle();
      expect(find.text('停止选中的进程？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('auto-refresh-settings')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(container.read(dashboardProvider).autoRefresh, isFalse);
      expect(find.text('自动刷新已关闭，可按 F5 手动刷新'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  testWidgets('large system text keeps minimum window usable', (tester) async {
    tester.view.physicalSize = const Size(980, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = await mount(tester, textScale: 1.3);
    expect(tester.takeException(), isNull);
    container
        .read(dashboardProvider.notifier)
        .selectService(container.read(dashboardProvider).services.first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  for (final scale in [1.0, 1.5, 2.0, 2.5]) {
    testWidgets('navigation toggles at ${scale * 100}% display scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(2560, 1440);
      tester.view.devicePixelRatio = scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(tester);
      final workspace = find.byKey(const ValueKey('fluent-workspace'));
      PaneDisplayMode mode() =>
          NavigationView.dataOf(tester.element(workspace)).displayMode;
      final wide = 2560 / scale >= 1150;
      if (wide) {
        final toggle = tester.getRect(find.byType(PaneToggleButton).first);
        final brand = tester.getRect(
          find.byKey(const ValueKey('navigation-brand')),
        );
        expect(brand.left - toggle.right, inInclusiveRange(0, 8));
      }
      expect(mode(), wide ? PaneDisplayMode.expanded : PaneDisplayMode.compact);
      final initialPosition = tester.getTopLeft(workspace).dx;
      await tester.tap(find.byType(PaneToggleButton).first);
      await tester.pumpAndSettle();
      expect(mode(), wide ? PaneDisplayMode.compact : PaneDisplayMode.expanded);
      if (wide) {
        expect(tester.getTopLeft(workspace).dx, lessThan(initialPosition));
        if (scale == 2.0) {
          await expectLater(
            find.byType(NavigationView),
            matchesGoldenFile('goldens/fluent_navigation_collapsed_200.png'),
          );
        }
        await tester.tap(find.byKey(const ValueKey('theme-toggle')));
        await tester.pumpAndSettle();
        container
            .read(dashboardProvider.notifier)
            .setSection(DashboardSection.all);
        await tester.pumpAndSettle();
        expect(mode(), PaneDisplayMode.compact);
      }
      await tester.tap(find.byType(PaneToggleButton).first);
      await tester.pumpAndSettle();
      expect(mode(), wide ? PaneDisplayMode.expanded : PaneDisplayMode.compact);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });
  }

  testWidgets('collapsed navigation survives resizing with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = await mount(tester, textScale: 1.3);
    await tester.tap(find.byType(PaneToggleButton).first);
    await tester.pumpAndSettle();
    final workspace = find.byKey(const ValueKey('fluent-workspace'));
    for (final width in [980.0, 1600.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 820);
      await tester.pumpAndSettle();
      expect(
        NavigationView.dataOf(tester.element(workspace)).displayMode,
        PaneDisplayMode.compact,
      );
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byType(PaneToggleButton).first);
    await tester.pumpAndSettle();
    expect(
      NavigationView.dataOf(tester.element(workspace)).displayMode,
      PaneDisplayMode.expanded,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  for (final width in [980.0, 1280.0]) {
    testWidgets('project content shares one text edge at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(tester);
      final controller = container.read(dashboardProvider.notifier);
      controller.addProject(
        name: '本地 API',
        workingDirectory: 'C:/workspace/api',
        command: 'python -m http.server 8000',
        port: 8000,
      );
      controller.setSection(DashboardSection.projects);
      await tester.pumpAndSettle();
      final name = tester.getTopLeft(find.text('本地 API'));
      final command = tester.getTopLeft(
        find.text('python -m http.server 8000'),
      );
      final restart = tester.getTopLeft(find.widgetWithText(Button, '重启'));
      expect(command.dx, name.dx);
      expect(restart.dx, name.dx);
      if (width == 1280) {
        await expectLater(
          find.byType(NavigationView),
          matchesGoldenFile('goldens/fluent_projects.png'),
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });
  }

  testWidgets('overview opens every service directly without navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = await mount(tester);
    await tester.tap(find.byKey(const ValueKey('open-all-services')));
    await tester.pumpAndSettle();
    expect(
      (container.read(browserLauncherProvider) as _Browser).opened,
      hasLength(5),
    );
    expect(
      container.read(dashboardProvider).section,
      DashboardSection.overview,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('service links open directly and support address search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = await mount(tester);
    final service = container.read(dashboardProvider).services.first;
    expect(find.text('node.exe'), findsNothing);
    expect(find.text('python.exe'), findsNothing);
    expect(find.text('Node'), findsNothing);
    expect(find.text('Python'), findsNothing);
    await tester.tap(find.byKey(ValueKey('open-service-${service.id}')));
    await tester.pumpAndSettle();
    expect((container.read(browserLauncherProvider) as _Browser).opened, [
      service.url,
    ]);
    expect(container.read(dashboardProvider).selectedServiceId, isNull);
    await tester.enterText(find.byType(TextBox).first, service.url.toString());
    await tester.pumpAndSettle();
    expect(container.read(dashboardProvider).filteredServices, [service]);
    await tester.tap(find.byKey(ValueKey('service-info-${service.id}')));
    await tester.pumpAndSettle();
    expect(container.read(dashboardProvider).selectedServiceId, service.id);
    expect(
      find.text('${service.processName} · PID ${service.pid}'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets(
    'theme controls preserve selected service and persist preference',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(tester);
      container
          .read(dashboardProvider.notifier)
          .selectService(container.read(dashboardProvider).services.first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('theme-toggle')));
      await tester.pumpAndSettle();
      expect(container.read(appearanceProvider), ThemeMode.dark);
      expect(
        (container.read(appearanceStoreProvider) as _MemoryAppearanceStore)
            .mode,
        ThemeMode.dark,
      );
      expect(container.read(dashboardProvider).selectedServiceId, isNotNull);
      expect(
        FluentTheme.of(
          tester.element(find.byKey(const ValueKey('service-details'))),
        ).brightness,
        Brightness.dark,
      );
      await expectLater(
        find.byType(NavigationView),
        matchesGoldenFile('goldens/fluent_dark_details.png'),
      );
      container
          .read(dashboardProvider.notifier)
          .setSection(DashboardSection.settings);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dark-mode-switch')));
      await tester.pumpAndSettle();
      expect(container.read(appearanceProvider), ThemeMode.light);
      await tester.tap(find.byKey(const ValueKey('system-theme-switch')));
      await tester.pumpAndSettle();
      expect(container.read(appearanceProvider), ThemeMode.system);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  testWidgets(
    'palette import validates, previews and saves without changing mode',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(tester);
      container
          .read(dashboardProvider.notifier)
          .setSection(DashboardSection.settings);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('import-palette')));
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('palette-source'));
      await expectLater(
        find.byType(Overlay).first,
        matchesGoldenFile('goldens/fluent_palette_import.png'),
      );
      await tester.enterText(input, '底色：#XYZ');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('apply-palette')))
            .onPressed,
        isNull,
      );
      final source = AppPalette.defaults.source.replaceAll(
        '#DFECD5',
        '#E5EBDD',
      );
      await tester.enterText(input, source);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Container>(
              find.descendant(
                of: find.byKey(const ValueKey('palette-preview')),
                matching: find.byKey(const ValueKey('palette-swatch-底色')),
              ),
            )
            .decoration,
        isA<BoxDecoration>().having(
          (value) => value.color,
          'color',
          const Color(0xFFE5EBDD),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('apply-palette')));
      await tester.pumpAndSettle();
      expect(
        container.read(paletteProvider).background,
        const Color(0xFFE5EBDD),
      );
      expect(
        (container.read(paletteStoreProvider) as _MemoryPaletteStore)
            .saved
            ?.background,
        const Color(0xFFE5EBDD),
      );
      expect(container.read(appearanceProvider), ThemeMode.light);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  testWidgets(
    'named palette history restores saved colors through Hero navigation',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(tester);
      container
          .read(dashboardProvider.notifier)
          .setSection(DashboardSection.settings);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settings-grid-3')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('save-palette')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('confirm-save-palette')),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byKey(const ValueKey('palette-name')), '艾背绿');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-save-palette')));
      await tester.pumpAndSettle();
      expect(container.read(paletteHistoryProvider).single.name, '艾背绿');
      final custom = AppPalette.parse(
        AppPalette.defaults.source.replaceAll('#DFECD5', '#E5EBDD'),
      );
      await container.read(paletteProvider.notifier).apply(custom, name: '浅绿');
      await tester.pumpAndSettle();
      final history = find.byKey(
        ValueKey('history-palette-${AppPalette.defaults.source}'),
      );
      await tester.ensureVisible(history);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(NavigationView),
        matchesGoldenFile('goldens/fluent_settings_history.png'),
      );
      await tester.tap(history);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(
        find
            .byType(Hero, skipOffstage: false)
            .evaluate()
            .where(
              (element) =>
                  (element.widget as Hero).tag ==
                  'palette-history-${AppPalette.defaults.source}',
            )
            .length,
        greaterThanOrEqualTo(2),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('apply-palette')));
      await tester.pumpAndSettle();
      expect(
        container.read(paletteProvider).source,
        AppPalette.defaults.source,
      );
      expect(container.read(paletteHistoryProvider).first.name, '艾背绿');
      expect(container.read(paletteHistoryProvider), hasLength(2));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  for (final scenario in [
    (width: 1280.0, mode: ThemeMode.light, textScale: 1.0),
    (width: 980.0, mode: ThemeMode.dark, textScale: 1.3),
  ]) {
    testWidgets(
      'palette editor aligns header and opens generator at ${scenario.width}',
      (tester) async {
        tester.view.physicalSize = Size(scenario.width, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = await mount(
          tester,
          themeMode: scenario.mode,
          textScale: scenario.textScale,
        );
        container
            .read(dashboardProvider.notifier)
            .setSection(DashboardSection.settings);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('import-palette')));
        await tester.pumpAndSettle();
        final header = find.byKey(const ValueKey('palette-editor-header'));
        final input = find.byKey(const ValueKey('palette-source'));
        final label = find.byKey(const ValueKey('palette-source-label'));
        final link = find.byKey(const ValueKey('palette-generator-link'));
        expect(tester.getTopLeft(header).dx, tester.getTopLeft(input).dx);
        expect(
          tester.getBottomRight(header).dy,
          lessThanOrEqualTo(tester.getTopLeft(label).dy),
        );
        expect(
          tester.getTopLeft(label).dx,
          lessThan(tester.getTopLeft(link).dx),
        );
        final scroll = find.byKey(const ValueKey('palette-editor-scroll'));
        final form = find.byKey(const ValueKey('palette-editor-form'));
        expect(
          tester.getCenter(form).dy,
          closeTo(tester.getCenter(scroll).dy, 1),
        );
        final draft = AppPalette.defaults.source.replaceAll(
          '#DFECD5',
          '#EEEEEE',
        );
        await tester.enterText(input, draft);
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect((container.read(browserLauncherProvider) as _Browser).opened, [
          Uri.parse('https://colors.xiaoxiaodong.ai/generator'),
        ]);
        expect(tester.widget<TextBox>(input).controller!.text, draft);
        expect(container.read(paletteProvider), AppPalette.defaults);
        expect(container.read(paletteHistoryProvider), isEmpty);
        if (scenario.mode == ThemeMode.dark) {
          await expectLater(
            find.byType(Overlay).first,
            matchesGoldenFile('goldens/fluent_palette_editor_large_text.png'),
          );
        }
        await tester.tap(find.text('编辑配色'));
        await tester.pumpAndSettle();
        expect(find.byType(PaletteImportDialog), findsNothing);
        expect(container.read(paletteProvider), AppPalette.defaults);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );
  }

  testWidgets(
    'palette editor scrolls on short windows with a fixed back button',
    (tester) async {
      tester.view.physicalSize = const Size(980, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(tester, textScale: 1.3);
      container
          .read(dashboardProvider.notifier)
          .setSection(DashboardSection.settings);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('import-palette')));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(980, 400);
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('palette-editor-header'));
      final headerPosition = tester.getTopLeft(header);
      final apply = find.byKey(const ValueKey('apply-palette'));
      await tester.ensureVisible(apply);
      await tester.pumpAndSettle();
      expect(apply.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(header), headerPosition);
      await tester.tap(find.text('编辑配色'));
      await tester.pumpAndSettle();
      expect(find.byType(PaletteImportDialog), findsNothing);
      expect(container.read(paletteHistoryProvider), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  testWidgets(
    'Hero editor cancels without saving and respects reduced motion',
    (tester) async {
      tester.view.physicalSize = const Size(980, 820);
      tester.view.devicePixelRatio = 1;
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final container = await mount(tester);
      container
          .read(dashboardProvider.notifier)
          .setSection(DashboardSection.settings);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('import-palette')));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(PaletteImportDialog));
      expect(
        (ModalRoute.of(context)! as PageRoute).transitionDuration,
        Duration.zero,
      );
      await tester.enterText(
        find.byKey(const ValueKey('palette-source')),
        AppPalette.defaults.source.replaceAll('#DFECD5', '#EEEEEE'),
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(
        container.read(paletteProvider).source,
        AppPalette.defaults.source,
      );
      expect(container.read(paletteHistoryProvider), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'settings exposes colors in compact single-layer cards in ${mode.name}',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = await mount(tester, themeMode: mode);
        container
            .read(dashboardProvider.notifier)
            .setSection(DashboardSection.settings);
        await tester.pumpAndSettle();
        final content = find.byKey(const ValueKey('settings-content'));
        expect(
          find.descendant(of: content, matching: find.byType(Card)),
          findsNWidgets(4),
        );
        final paletteCard = find.byKey(const ValueKey('settings-section-配色'));
        expect(tester.getSize(paletteCard).width, lessThanOrEqualTo(360));
        expect(tester.getSize(paletteCard).height, lessThan(280));
        expect(
          find.descendant(of: paletteCard, matching: find.byType(Card)),
          findsNothing,
        );
        expect(find.text('艾背绿'), findsOneWidget);
        expect(find.text('#DFECD5'), findsOneWidget);
        expect(find.text('马尔斯绿'), findsOneWidget);
        expect(find.text('#BA2F7B'), findsOneWidget);
        expect(find.text('localhost:8080'), findsNothing);
        await expectLater(
          find.byType(NavigationView),
          matchesGoldenFile('goldens/fluent_settings_${mode.name}.png'),
        );
        tester.view.physicalSize = const Size(980, 820);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('settings-grid-2')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );
  }

  testWidgets(
    'deleting history keeps active colors and clears the empty gallery',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await mount(tester);
      final controller = container.read(paletteProvider.notifier);
      await controller.apply(AppPalette.defaults, name: '艾背绿');
      final custom = AppPalette.parse(
        AppPalette.defaults.source.replaceAll('#DFECD5', '#E5EBDD'),
      );
      await controller.apply(custom, name: '浅绿');
      container
          .read(dashboardProvider.notifier)
          .setSection(DashboardSection.settings);
      await tester.pumpAndSettle();
      final currentDelete = find.byKey(
        ValueKey('delete-palette-${custom.source}'),
      );
      await tester.ensureVisible(currentDelete);
      await tester.tap(currentDelete);
      await tester.pumpAndSettle();
      expect(container.read(paletteProvider).source, custom.source);
      expect(container.read(paletteHistoryProvider).single.name, '艾背绿');
      final lastDelete = find.byKey(
        ValueKey('delete-palette-${AppPalette.defaults.source}'),
      );
      await tester.ensureVisible(lastDelete);
      await tester.tap(lastDelete);
      await tester.pumpAndSettle();
      expect(container.read(paletteProvider).source, custom.source);
      expect(container.read(paletteHistoryProvider), isEmpty);
      expect(find.text('暂无历史配色'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  testWidgets(
    'native title bar follows manual theme, palette and system brightness',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final calls = <MethodCall>[];
      const channel = MethodChannel('port_pilot/window_theme');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
      final container = await mount(tester);
      expect(calls.last.method, 'apply');
      expect(
        calls.last.arguments['background'],
        AppPalette.defaults.background.toARGB32(),
      );
      expect(calls.last.arguments['dark'], isFalse);
      await tester.tap(find.byKey(const ValueKey('theme-toggle')));
      await tester.pumpAndSettle();
      final darkTheme = AppPalette.defaults.theme(Brightness.dark);
      expect(
        calls.last.arguments['background'],
        darkTheme.micaBackgroundColor.toARGB32(),
      );
      expect(
        calls.last.arguments['foreground'],
        darkTheme.typography.body!.color!.toARGB32(),
      );
      expect(calls.last.arguments['dark'], isTrue);
      final custom = AppPalette.parse(
        AppPalette.defaults.source.replaceAll('#DFECD5', '#FADADD'),
      );
      await container.read(paletteProvider.notifier).apply(custom);
      await tester.pumpAndSettle();
      expect(
        calls.last.arguments['background'],
        custom.theme(Brightness.dark).micaBackgroundColor.toARGB32(),
      );
      await container
          .read(appearanceProvider.notifier)
          .setMode(ThemeMode.system);
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.light;
      await tester.pumpAndSettle();
      expect(calls.last.arguments['background'], custom.background.toARGB32());
      expect(calls.last.arguments['dark'], isFalse);
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      await tester.pumpAndSettle();
      expect(calls.last.arguments['dark'], isTrue);
      final count = calls.length;
      container
          .read(dashboardProvider.notifier)
          .setSection(DashboardSection.settings);
      await tester.pumpAndSettle();
      expect(calls, hasLength(count));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  testWidgets(
    'service row actions open, preview, copy and confirm stop directly',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? clipboard;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final container = await mount(tester);
      container
          .read(dashboardProvider.notifier)
          .setSection(DashboardSection.all);
      await tester.pumpAndSettle();
      final service = container.read(dashboardProvider).services.first;
      await tester.tap(find.byKey(ValueKey('service-open-${service.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('service-preview-${service.id}')));
      await tester.pumpAndSettle();
      final browser = container.read(browserLauncherProvider) as _Browser;
      expect(browser.opened, [service.url]);
      expect(browser.previews, [service.url]);
      await tester.tap(find.byKey(ValueKey('service-copy-${service.id}')));
      await tester.pumpAndSettle();
      expect(clipboard, service.url.toString());
      await tester.tap(find.byKey(ValueKey('service-stop-${service.id}')));
      await tester.pumpAndSettle();
      expect(find.text('结束进程？'), findsOneWidget);
      final processes = container.read(processControllerProvider) as _Processes;
      expect(processes.terminated, isEmpty);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(processes.terminated, isEmpty);
      await tester.tap(find.byKey(ValueKey('service-stop-${service.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('结束'));
      await tester.pumpAndSettle();
      expect(processes.terminated, [service.pid]);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );

  for (final width in [980.0, 1280.0]) {
    testWidgets(
      'details sheet animates opening, closing and interruption at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = await mount(tester);
        final controller = container.read(dashboardProvider.notifier);
        controller.setSection(DashboardSection.all);
        await tester.pumpAndSettle();
        final services = container.read(dashboardProvider).services;
        await tester.tap(
          find.byKey(ValueKey('service-info-${services.first.id}')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final fade = find.byKey(const ValueKey('details-fade'));
        final opening = tester.widget<FadeTransition>(fade).opacity.value;
        expect(opening, allOf(greaterThan(0), lessThan(1)));
        expect(
          tester
              .widget<SlideTransition>(
                find.byKey(const ValueKey('details-slide')),
              )
              .position
              .value
              .dx,
          greaterThan(0),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
        await expectLater(
          find.byType(NavigationView),
          matchesGoldenFile('goldens/fluent_services_${width.toInt()}.png'),
        );
        await tester.tap(find.byKey(const ValueKey('close-service-details')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          tester.widget<FadeTransition>(fade).opacity.value,
          allOf(greaterThan(0), lessThan(1)),
        );
        controller.selectService(services[1]);
        await tester.pumpAndSettle();
        expect(
          container.read(dashboardProvider).selectedServiceId,
          services[1].id,
        );
        expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
        controller.clearSelection();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('service-details')), findsNothing);
        expect(find.byKey(const ValueKey('service-list')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );
  }

  testWidgets('details sheet respects reduced motion', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1;
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    final container = await mount(tester);
    final controller = container.read(dashboardProvider.notifier);
    controller.selectService(container.read(dashboardProvider).services.first);
    await tester.pump();
    expect(
      tester
          .widget<FadeTransition>(find.byKey(const ValueKey('details-fade')))
          .opacity
          .value,
      1,
    );
    controller.clearSelection();
    await tester.pump();
    expect(find.byKey(const ValueKey('service-details')), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  for (final width in [980.0, 1280.0, 1920.0]) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
        'adaptive details width=$width theme=${mode.name} never overlap list',
        (tester) async {
          tester.view.physicalSize = Size(width, 820);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final container = await mount(tester, themeMode: mode);
          expect(
            find.byKey(
              ValueKey(width >= 1920 ? 'overview-columns' : 'overview-stacked'),
            ),
            findsOneWidget,
          );
          container
              .read(dashboardProvider.notifier)
              .selectService(container.read(dashboardProvider).services.first);
          await tester.pumpAndSettle();
          final details = find.byKey(const ValueKey('service-details'));
          final panelColor = tester.widget<Card>(details).backgroundColor!;
          expect(panelColor.a, 1);
          expect(
            panelColor.computeLuminance(),
            mode == ThemeMode.dark ? lessThan(0.2) : greaterThan(0.5),
          );
          if (width >= 1280) {
            expect(
              find.byKey(const ValueKey('details-layout-split')),
              findsOneWidget,
            );
            final listRect = tester.getRect(
              find.byKey(const ValueKey('service-list')),
            );
            final detailRect = tester.getRect(details);
            expect(listRect.right, lessThanOrEqualTo(detailRect.left));
          } else {
            expect(
              find.byKey(const ValueKey('details-layout-single')),
              findsOneWidget,
            );
            expect(find.byKey(const ValueKey('service-list')), findsNothing);
            await tester.tap(find.byTooltip('返回服务列表'));
            await tester.pumpAndSettle();
            expect(find.byKey(const ValueKey('service-list')), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          container.dispose();
        },
      );
    }
  }
}
