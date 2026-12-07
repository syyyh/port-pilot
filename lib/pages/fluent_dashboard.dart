import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_info.dart';
import '../state/update_controller.dart';
import '../widgets/update_settings.dart';
import '../widgets/setting_row.dart';
import '../models/port_service.dart';
import '../state/dashboard_controller.dart';
import '../state/appearance_controller.dart';
import '../state/palette_controller.dart';
import '../widgets/window_theme_sync.dart';
import '../widgets/service_details_transition.dart';

class FluentPortPilot extends ConsumerWidget {
  const FluentPortPilot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(appearanceProvider);
    final palette = ref.watch(paletteProvider);
    final light = palette.theme(Brightness.light);
    final dark = palette.theme(Brightness.dark);
    return FluentApp(
      title: 'PortPilot',
      debugShowCheckedModeBanner: false,
      themeMode: mode,
      theme: light,
      darkTheme: dark,
      builder: (context, child) {
        final brightness = mode == ThemeMode.system
            ? MediaQuery.platformBrightnessOf(context)
            : mode == ThemeMode.dark
            ? Brightness.dark
            : Brightness.light;
        final theme = brightness == Brightness.dark ? dark : light;
        return WindowThemeSync(
          background: theme.micaBackgroundColor,
          foreground: theme.typography.body!.color!,
          dark: brightness == Brightness.dark,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const FluentDashboard(),
    );
  }
}

class FluentDashboard extends ConsumerStatefulWidget {
  const FluentDashboard({super.key});

  @override
  ConsumerState<FluentDashboard> createState() => _FluentDashboardState();
}

class _FluentDashboardState extends ConsumerState<FluentDashboard> {
  final search = TextEditingController();
  bool _paneCollapsed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(updateProvider.notifier).check(automatic: true);
    });
  }

  DashboardController get controller => ref.read(dashboardProvider.notifier);

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action, {String? success}) async {
    try {
      await action();
      if (mounted && success != null) notify(success);
    } catch (error) {
      if (mounted) notify(error.toString(), error: true);
    }
  }

  void notify(String message, {bool error = false}) {
    displayInfoBar(
      context,
      builder: (context, close) => InfoBar(
        title: Text(message),
        severity: error ? InfoBarSeverity.error : InfoBarSeverity.success,
        onClose: close,
      ),
    );
  }

  void setAutoRefresh(bool value) {
    controller.setAutoRefresh(value);
    notify(value ? '自动刷新已开启' : '自动刷新已关闭，可按 F5 手动刷新');
  }

  Future<bool> confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => ContentDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            Button(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> addProject() async {
    final project = await showDialog<ProjectDraft>(
      context: context,
      builder: (_) => const FluentProjectDialog(),
    );
    if (project == null || !mounted) return;
    controller.addProject(
      name: project.name,
      workingDirectory: project.directory,
      command: project.command,
      port: project.port,
      previewUrl: project.url,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dashboardProvider);
    ref.listen(updateProvider, (previous, next) {
      if (next.phase == UpdatePhase.available &&
          previous?.phase != UpdatePhase.available &&
          !ref.read(updatePreferenceProvider).muteReminders) {
        displayInfoBar(
          context,
          builder: (context, close) => InfoBar(
            title: Text('发现新版本 v${next.release!.version}'),
            action: Button(
              onPressed: () {
                controller.setSection(DashboardSection.settings);
                close();
              },
              child: const Text('查看更新'),
            ),
            onClose: close,
          ),
        );
      }
    });
    final sections = [
      DashboardSection.overview,
      DashboardSection.all,
      DashboardSection.projects,
      DashboardSection.settings,
    ];
    final selected = state.section == DashboardSection.running
        ? 1
        : sections.indexOf(state.section);
    if (search.text != state.search) search.text = state.search;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f5): controller.refresh,
        const SingleActivator(LogicalKeyboardKey.escape):
            controller.clearSelection,
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wideNavigation = constraints.maxWidth >= 1150;
            final expanded = wideNavigation && !_paneCollapsed;
            Widget page(int index) => Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                key: const ValueKey('fluent-workspace'),
                constraints: const BoxConstraints(maxWidth: 1440),
                child: _workspace(index, state),
              ),
            );
            return NavigationView(
              pane: NavigationPane(
                selected: selected < 0 ? 0 : selected,
                onChanged: (index) => controller.setSection(sections[index]),
                displayMode: expanded
                    ? PaneDisplayMode.expanded
                    : PaneDisplayMode.compact,
                toggleButton: Builder(
                  builder: (paneContext) => PaneToggleButton(
                    key: const ValueKey('navigation-toggle'),
                    onPressed: () {
                      final navigation = NavigationView.of(paneContext);
                      if (wideNavigation) {
                        navigation.compactOverlayOpen = false;
                        setState(() => _paneCollapsed = expanded);
                      } else {
                        navigation.togglePane();
                      }
                    },
                  ),
                ),
                size: const NavigationPaneSize(
                  openWidth: 208,
                  compactWidth: 56,
                ),
                header: const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Row(
                    key: ValueKey('navigation-brand'),
                    children: [
                      Image(
                        image: AssetImage('assets/branding/portpilot.png'),
                        width: 32,
                        height: 32,
                        excludeFromSemantics: true,
                      ),
                      SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'PortPilot',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                items: [
                  PaneItem(
                    icon: const Icon(FluentIcons.view_dashboard),
                    title: const Text('总览'),
                    body: page(0),
                  ),
                  PaneItem(
                    icon: const Icon(FluentIcons.server),
                    title: const Text('本地服务'),
                    body: page(1),
                  ),
                  PaneItem(
                    icon: const Icon(FluentIcons.folder),
                    title: const Text('启动项目'),
                    body: page(2),
                  ),
                ],
                footerItems: [
                  PaneItem(
                    icon: const Icon(FluentIcons.settings),
                    title: const Text('设置'),
                    body: page(3),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _workspace(int index, DashboardState state) {
    final title = ['总览', '本地服务', '启动项目', '设置'][index];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: FluentTheme.of(context).typography.title,
                ),
              ),
              Tooltip(
                message: '打开所有发现的服务',
                child: Button(
                  key: const ValueKey('open-all-services'),
                  onPressed: state.services.isEmpty
                      ? null
                      : () => run(() async {
                          await controller.openAllServices();
                        }),
                  child: Text('全部打开 (${state.services.length})'),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: addProject,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(FluentIcons.add, size: 14),
                    SizedBox(width: 8),
                    Text('添加项目'),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: FluentTheme.of(context).brightness == Brightness.dark
                    ? '切换为浅色模式'
                    : '切换为深色模式',
                child: IconButton(
                  key: const ValueKey('theme-toggle'),
                  icon: Icon(
                    FluentTheme.of(context).brightness == Brightness.dark
                        ? FluentIcons.sunny
                        : FluentIcons.clear_night,
                    size: 18,
                  ),
                  onPressed: () => setDarkMode(
                    FluentTheme.of(context).brightness != Brightness.dark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (index < 2) ...[
            LayoutBuilder(
              builder: (context, constraints) => Row(
                children: [
                  Expanded(
                    child: TextBox(
                      controller: search,
                      placeholder: '搜索地址或端口',
                      prefix: const Padding(
                        padding: EdgeInsets.only(left: 10),
                        child: Icon(FluentIcons.search, size: 14),
                      ),
                      suffix: state.search.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(FluentIcons.clear, size: 12),
                              onPressed: () => controller.setSearch(''),
                            ),
                      onChanged: (value) {
                        controller.setSearch(value);
                        if (value.isNotEmpty && index == 0) {
                          controller.setSection(DashboardSection.all);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  ToggleSwitch(
                    key: const ValueKey('auto-refresh-toolbar'),
                    checked: state.autoRefresh,
                    content: const Text('自动刷新'),
                    onChanged: setAutoRefresh,
                  ),
                  const SizedBox(width: 12),
                  Tooltip(
                    message: '刷新 · F5',
                    child: IconButton(
                      icon: state.isLoading
                          ? const SizedBox.square(
                              dimension: 16,
                              child: ProgressRing(strokeWidth: 2.0),
                            )
                          : const Icon(FluentIcons.refresh, size: 16),
                      onPressed: state.isLoading ? null : controller.refresh,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (state.error != null && index < 2) ...[
            InfoBar(
              title: const Text('扫描失败'),
              content: Text(state.error!),
              severity: InfoBarSeverity.warning,
              action: Button(
                onPressed: controller.refresh,
                child: const Text('重试'),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Expanded(
            child: switch (index) {
              0 => _overview(state),
              1 => _services(state),
              2 => _projects(state),
              _ => _settings(state),
            },
          ),
        ],
      ),
    );
  }

  Widget _overview(DashboardState state) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 1120;
      final metrics = [
        ('监听端口', state.services.length),
        ('启动项目', state.projects.length),
      ];
      return ListView(
        children: [
          if (state.services.isNotEmpty) ...[
            Row(
              children: [
                for (final (index, metric) in metrics.indexed) ...[
                  if (index > 0) const SizedBox(width: 16),
                  Expanded(
                    flex: wide ? (index == 0 ? 7 : 4) : 1,
                    child: _metric(metric.$1, metric.$2),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 20),
          ],
          if (wide)
            Row(
              key: const ValueKey('overview-columns'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 7, child: _overviewServices(state)),
                const SizedBox(width: 16),
                Expanded(flex: 4, child: _overviewProjects(state)),
              ],
            )
          else
            Column(
              key: const ValueKey('overview-stacked'),
              children: [
                _overviewServices(state),
                const SizedBox(height: 16),
                _overviewProjects(state),
              ],
            ),
        ],
      );
    },
  );

  Widget _overviewServices(DashboardState state) => Card(
    key: const ValueKey('overview-services'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '本地服务',
                style: FluentTheme.of(context).typography.subtitle,
              ),
            ),
            HyperlinkButton(
              onPressed: () => controller.setSection(DashboardSection.all),
              child: const Text('查看全部'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (state.services.isEmpty)
          _empty(
            '暂无监听服务',
            action: Button(
              onPressed: controller.refresh,
              child: const Text('扫描服务'),
            ),
          )
        else ...[
          for (final service in state.services.take(5))
            _serviceRow(service, state),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Text('${state.services.length} 个服务'),
            const Spacer(),
            if (state.lastRefreshed != null)
              Text(_timestamp(state.lastRefreshed!)),
          ],
        ),
      ],
    ),
  );

  Widget _overviewProjects(DashboardState state) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '启动项目',
                style: FluentTheme.of(context).typography.subtitle,
              ),
            ),
            HyperlinkButton(
              onPressed: () => controller.setSection(DashboardSection.projects),
              child: const Text('管理项目'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (state.projects.isEmpty)
          _empty(
            '暂无项目',
            action: Button(onPressed: addProject, child: const Text('添加项目')),
          )
        else ...[
          for (final project in state.projects.take(3)) _projectRow(project),
        ],
      ],
    ),
  );

  Widget _metric(String label, int value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      const SizedBox(height: 4),
      Text('$value', style: FluentTheme.of(context).typography.titleLarge),
    ],
  );

  Widget _empty(String label, {Widget? action}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
    child: Row(
      children: [
        const Icon(FluentIcons.info, size: 18),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
        if (action != null) ...[const SizedBox(width: 12), action],
      ],
    ),
  );

  Widget _serviceRow(
    PortService service,
    DashboardState state, {
    bool selectable = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 760 ||
            MediaQuery.textScalerOf(context).scale(14) > 17;
        final address = Row(
          children: [
            if (selectable) ...[
              Checkbox(
                checked: state.selectedServiceIds.contains(service.id),
                onChanged: (_) => controller.toggleServiceSelection(service),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Tooltip(
                  message: service.url.toString(),
                  child: HyperlinkButton(
                    key: ValueKey('open-service-${service.id}'),
                    style: const ButtonStyle(
                      padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(vertical: 6),
                      ),
                    ),
                    onPressed: () =>
                        run(() => controller.openBrowser(service.url)),
                    child: Text(
                      service.url.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
        if (!selectable) {
          return Row(
            children: [
              Expanded(child: address),
              const SizedBox(width: 8),
              Tooltip(
                message: '服务详情',
                child: IconButton(
                  key: ValueKey('service-info-${service.id}'),
                  icon: const Icon(FluentIcons.info, size: 16),
                  onPressed: () => controller.selectService(service),
                ),
              ),
            ],
          );
        }
        final actions = Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Button(
              key: ValueKey('service-open-${service.id}'),
              onPressed: () => run(() => controller.openBrowser(service.url)),
              child: const Text('打开'),
            ),
            Button(
              key: ValueKey('service-preview-${service.id}'),
              onPressed: () => run(() async {
                await controller.preview(service.url);
              }),
              child: const Text('独立窗口'),
            ),
            Tooltip(
              message: '复制地址',
              child: Button(
                key: ValueKey('service-copy-${service.id}'),
                onPressed: () => copyServiceUrl(service),
                child: const Text('复制地址'),
              ),
            ),
            Button(
              key: ValueKey('service-info-${service.id}'),
              onPressed: () => controller.selectService(service),
              child: const Text('详情'),
            ),
            Button(
              key: ValueKey('service-stop-${service.id}'),
              onPressed: () => stopService(service),
              child: const Text('停止'),
            ),
          ],
        );
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              address,
              const SizedBox(height: 6),
              Padding(
                padding: EdgeInsets.only(left: selectable ? 32 : 0),
                child: actions,
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: address),
            const SizedBox(width: 12),
            actions,
          ],
        );
      },
    ),
  );

  Future<void> copyServiceUrl(PortService service) => run(() async {
    await Clipboard.setData(ClipboardData(text: service.url.toString()));
    if (mounted) notify('地址已复制');
  });

  Future<void> stopService(PortService service) async {
    if (await confirm(
      '结束进程？',
      '${service.processName}（PID ${service.pid}）中未保存的内容可能丢失。',
      '结束',
    )) {
      await run(() => controller.terminateService(service));
    }
  }

  Widget _services(DashboardState state) => LayoutBuilder(
    builder: (context, constraints) {
      final selected = state.selectedService;
      final list = Column(
        key: const ValueKey('service-list'),
        children: [
          SizedBox(
            height: 44,
            child: Row(
              children: [
                Checkbox(
                  checked:
                      state.filteredServices.isNotEmpty &&
                      state.filteredServices.every(
                        (item) => state.selectedServiceIds.contains(item.id),
                      ),
                  onChanged: (_) =>
                      controller.toggleAllServices(state.filteredServices),
                ),
                const SizedBox(width: 12),
                Text(
                  state.selectedServiceIds.isEmpty
                      ? '${state.filteredServices.length} 个服务'
                      : '已选 ${state.selectedServiceIds.length} 项',
                ),
                const Spacer(),
                if (state.selectedServiceIds.isNotEmpty)
                  Button(
                    onPressed: () async {
                      if (await confirm(
                        '停止选中的进程？',
                        '未保存的内容可能丢失；同一进程只会结束一次。',
                        '停止',
                      )) {
                        await run(() async {
                          final result = await controller
                              .terminateSelectedServices();
                          if (result.failures.isNotEmpty) {
                            throw StateError('${result.failures}');
                          }
                        });
                      }
                    },
                    child: const Text('停止'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: state.filteredServices.isEmpty
                ? Align(
                    alignment: Alignment.topCenter,
                    child: Card(
                      child: _empty(
                        state.search.isEmpty ? '暂无监听服务' : '没有匹配的服务',
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: state.filteredServices.length,
                    itemBuilder: (_, index) => _serviceRow(
                      state.filteredServices[index],
                      state,
                      selectable: true,
                    ),
                  ),
          ),
        ],
      );
      final wide = constraints.maxWidth >= 900;
      return ServiceDetailsTransition(
        list: list,
        details: selected == null
            ? null
            : _details(selected, state, compact: !wide),
        wide: wide,
        panelWidth: (constraints.maxWidth * 0.36).clamp(320.0, 400.0),
      );
    },
  );

  Widget _details(
    PortService service,
    DashboardState state, {
    bool compact = false,
  }) {
    final firewall = state.firewallStatuses[service.port];
    final busy = state.firewallBusyPorts.contains(service.port);
    return Card(
      key: const ValueKey('service-details'),
      backgroundColor: Color.alphaBlend(
        FluentTheme.of(context).cardColor,
        FluentTheme.of(context).micaBackgroundColor,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (compact) ...[
                Tooltip(
                  message: '返回服务列表',
                  child: IconButton(
                    icon: const Icon(FluentIcons.back, size: 16),
                    onPressed: controller.clearSelection,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  '服务详情',
                  style: FluentTheme.of(context).typography.subtitle,
                ),
              ),
              IconButton(
                key: const ValueKey('close-service-details'),
                onPressed: controller.clearSelection,
                icon: const Icon(FluentIcons.clear, size: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                Text(
                  ':${service.port}',
                  style: FluentTheme.of(context).typography.titleLarge,
                ),
                const SizedBox(height: 8),
                Text('${service.processName} · PID ${service.pid}'),
                const SizedBox(height: 12),
                SelectableText(service.url.toString()),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: () =>
                          run(() => controller.openBrowser(service.url)),
                      child: const Text('打开'),
                    ),
                    Button(
                      onPressed: () => run(() async {
                        await controller.preview(service.url);
                      }),
                      child: const Text('独立窗口'),
                    ),
                    Tooltip(
                      message: '复制地址',
                      child: IconButton(
                        icon: const Icon(FluentIcons.copy, size: 16),
                        onPressed: () => copyServiceUrl(service),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const Text('监听地址'),
                const SizedBox(height: 6),
                SelectableText(service.addressLabel),
                const SizedBox(height: 16),
                const Text('启动命令'),
                const SizedBox(height: 6),
                SelectableText(service.commandLine),
                const SizedBox(height: 20),
                Text(
                  '局域网访问',
                  style: FluentTheme.of(context).typography.bodyStrong,
                ),
                const SizedBox(height: 8),
                if (!service.acceptsLanConnections)
                  const InfoBar(
                    title: Text('仅监听本机'),
                    content: Text('需要修改服务监听地址才能从局域网访问。'),
                    severity: InfoBarSeverity.info,
                  )
                else if (firewall != null)
                  Text(firewall.isAllowed ? '检测到放行规则' : '未检测到放行规则'),
                if (firewall?.lanUrl != null && service.acceptsLanConnections)
                  SelectableText('${firewall!.lanUrl}'),
                if (state.firewallErrors[service.port] != null)
                  Text(state.firewallErrors[service.port]!),
                const SizedBox(height: 12),
                Button(
                  onPressed: busy
                      ? null
                      : () => controller.inspectFirewall(service.port),
                  child: Text(busy ? '正在检查…' : '检查状态'),
                ),
                if (service.acceptsLanConnections &&
                    firewall != null &&
                    !firewall.isAllowed) ...[
                  const SizedBox(height: 8),
                  Button(
                    onPressed: busy
                        ? null
                        : () async {
                            if (await confirm(
                              '允许局域网访问？',
                              '只开放当前 TCP 端口，范围为 Private 网络和本地子网。Windows 将按需请求管理员权限。',
                              '允许',
                            )) {
                              await run(
                                () => controller.allowLanAccess(service.port),
                              );
                            }
                          },
                    child: const Text('允许局域网访问'),
                  ),
                ],
                if (firewall?.isManaged == true) ...[
                  const SizedBox(height: 8),
                  Button(
                    onPressed: busy
                        ? null
                        : () async {
                            if (await confirm(
                              '撤销规则？',
                              '只撤销 PortPilot 为当前端口创建的规则。',
                              '撤销',
                            )) {
                              await run(
                                () => controller.revokeLanAccess(service.port),
                              );
                            }
                          },
                    child: const Text('撤销本工具的规则'),
                  ),
                ],
                const SizedBox(height: 16),
                const Text('TCP 监听不代表网页已经响应。'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Button(
            onPressed: () => stopService(service),
            child: const Text('结束进程'),
          ),
        ],
      ),
    );
  }

  Widget _projects(DashboardState state) => state.projects.isEmpty
      ? Align(
          alignment: Alignment.topCenter,
          child: Card(
            child: _empty(
              '暂无项目',
              action: Button(onPressed: addProject, child: const Text('添加项目')),
            ),
          ),
        )
      : ListView.separated(
          itemCount: state.projects.length,
          separatorBuilder: (_, index) => const SizedBox(height: 12),
          itemBuilder: (_, index) =>
              Card(child: _projectRow(state.projects[index], full: true)),
        );

  Widget _projectRow(LaunchProject project, {bool full = false}) {
    final busy =
        project.status == ProjectRuntimeStatus.starting ||
        project.status == ProjectRuntimeStatus.stopping;
    final running = project.status == ProjectRuntimeStatus.running;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(FluentIcons.folder, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (full)
                      Text(
                        project.workingDirectory,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              Text(switch (project.status) {
                ProjectRuntimeStatus.running => '运行中',
                ProjectRuntimeStatus.starting => '启动中',
                ProjectRuntimeStatus.stopping => '停止中',
                ProjectRuntimeStatus.failed => '启动失败',
                _ => '已停止',
              }),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: busy
                    ? null
                    : () => run(
                        () => running
                            ? controller.openBrowser(project.url)
                            : controller.startProject(project.id),
                      ),
                child: Text(running ? '打开' : '启动'),
              ),
            ],
          ),
          if (full) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(left: 32),
              child: SelectableText(project.command),
            ),
            if (project.error != null) ...[
              const SizedBox(height: 8),
              InfoBar(
                title: Text(project.error!),
                severity: InfoBarSeverity.error,
              ),
            ],
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(left: 32),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Button(
                    onPressed: busy
                        ? null
                        : () =>
                              run(() => controller.restartProject(project.id)),
                    child: const Text('重启'),
                  ),
                  Button(
                    onPressed: !running || busy
                        ? null
                        : () async {
                            if (await confirm('停止项目？', project.name, '停止')) {
                              await run(
                                () => controller.stopProject(project.id),
                              );
                            }
                          },
                    child: const Text('停止'),
                  ),
                  Button(
                    onPressed: !running
                        ? null
                        : () => run(() async {
                            await controller.preview(project.url);
                          }),
                    child: const Text('独立窗口'),
                  ),
                  Button(
                    onPressed: busy
                        ? null
                        : () async {
                            if (await confirm(
                              '移除项目？',
                              '移除配置不会停止已经启动的进程。',
                              '移除',
                            )) {
                              controller.removeProject(project.id);
                            }
                          },
                    child: const Text('移除'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> editPalette(AppPalette palette, {SavedPalette? saved}) async {
    final tag = saved == null
        ? 'current-palette'
        : 'palette-history-${saved.id}';
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    final result = await Navigator.of(context).push<AppPalette>(
      PageRouteBuilder(
        transitionDuration: duration,
        reverseTransitionDuration: duration,
        pageBuilder: (context, animation, secondaryAnimation) =>
            PaletteImportDialog(palette: palette, heroTag: tag),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              ),
              child: child,
            ),
      ),
    );
    if (result == null || !mounted) return;
    await run(
      () => ref
          .read(paletteProvider.notifier)
          .apply(
            result,
            name: result.source == palette.source ? saved?.name : null,
          ),
      success: '配色已应用并保存',
    );
  }

  Future<void> savePalette() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const PaletteNameDialog(),
    );
    if (name == null || !mounted) return;
    await run(
      () => ref
          .read(paletteProvider.notifier)
          .apply(ref.read(paletteProvider), name: name),
      success: '配色已保存',
    );
  }

  Widget _settingsSection(String title, List<Widget> children) => Card(
    key: ValueKey('settings-section-$title'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: FluentTheme.of(context).typography.subtitle),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
  );

  Widget _settingRow(String label, Widget control) =>
      SettingRow(label: label, control: control);

  Widget _settingsGrid(int columns, List<Widget> children) {
    final groups = switch (columns) {
      1 => [children],
      2 => [
        [children[0], children[2]],
        [children[1], children[3]],
      ],
      3 => [
        [children[0]],
        [children[1]],
        [children[2], children[3]],
      ],
      _ => children.map((child) => [child]).toList(),
    };
    return Row(
      key: ValueKey('settings-grid-$columns'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, group) in groups.indexed) ...[
          if (index > 0) const SizedBox(width: 16),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (position, child) in group.indexed) ...[
                if (position > 0) const SizedBox(height: 16),
                child,
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _settings(DashboardState state) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = ((constraints.maxWidth + 16) / 320).floor().clamp(1, 4);
      final width = ((constraints.maxWidth - (columns - 1) * 16) / columns)
          .clamp(0.0, 360.0);
      final palette = ref.watch(paletteProvider);
      final history = ref.watch(paletteHistoryProvider);
      return ListView(
        key: const ValueKey('settings-content'),
        children: [
          _settingsGrid(columns, [
            SizedBox(
              width: width,
              child: _settingsSection('配色', [
                Hero(
                  tag: 'current-palette',
                  child: PalettePreview(palette: palette),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      key: const ValueKey('import-palette'),
                      onPressed: () => editPalette(palette),
                      child: const Text('导入配色'),
                    ),
                    Button(
                      key: const ValueKey('save-palette'),
                      onPressed: savePalette,
                      child: const Text('保存配色'),
                    ),
                  ],
                ),
              ]),
            ),
            SizedBox(
              width: width,
              child: _settingsSection('外观', [
                _settingRow(
                  '深色模式',
                  ToggleSwitch(
                    key: const ValueKey('dark-mode-switch'),
                    checked:
                        FluentTheme.of(context).brightness == Brightness.dark,
                    onChanged: setDarkMode,
                  ),
                ),
                _settingRow(
                  '跟随系统',
                  ToggleSwitch(
                    key: const ValueKey('system-theme-switch'),
                    checked: ref.watch(appearanceProvider) == ThemeMode.system,
                    onChanged: (enabled) => run(
                      () => ref
                          .read(appearanceProvider.notifier)
                          .setMode(
                            enabled
                                ? ThemeMode.system
                                : FluentTheme.of(context).brightness ==
                                      Brightness.dark
                                ? ThemeMode.dark
                                : ThemeMode.light,
                          ),
                    ),
                  ),
                ),
                _settingRow(
                  '显示缩放',
                  Text('${(View.of(context).devicePixelRatio * 100).round()}%'),
                ),
                _settingRow(
                  '窗口像素',
                  Text(
                    '${View.of(context).physicalSize.width.round()} × ${View.of(context).physicalSize.height.round()}',
                  ),
                ),
              ]),
            ),
            SizedBox(
              width: width,
              child: _settingsSection('扫描', [
                _settingRow(
                  '自动刷新',
                  ToggleSwitch(
                    key: const ValueKey('auto-refresh-settings'),
                    checked: state.autoRefresh,
                    onChanged: setAutoRefresh,
                  ),
                ),
                _settingRow('扫描间隔', const Text('完成后 3 秒')),
                _settingRow('扫描超时', const Text('20 秒')),
              ]),
            ),
            SizedBox(
              width: width,
              child: _settingsSection('应用', [
                _settingRow('项目配置', const Text('关闭软件后清空')),
                _settingRow('刷新', const Text('F5')),
                _settingRow('关闭详情', const Text('Esc')),
                _settingRow('版本', const Text(AppInfo.version)),
                _settingRow(
                  '项目主页',
                  HyperlinkButton(
                    style: const ButtonStyle(
                      padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(vertical: 5),
                      ),
                    ),
                    onPressed: () => run(
                      () =>
                          controller.openBrowser(Uri.parse(AppInfo.repository)),
                    ),
                    child: const Text('GitHub'),
                  ),
                ),
                const UpdateSettings(),
              ]),
            ),
          ]),
          const SizedBox(height: 32),
          Text('历史配色', style: FluentTheme.of(context).typography.subtitle),
          const SizedBox(height: 12),
          if (history.isEmpty)
            const Text('暂无历史配色')
          else
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final entry in history)
                  SizedBox(
                    width: width,
                    child: Card(
                      child: Column(
                        key: ValueKey('history-entry-${entry.id}'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  entry.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (entry.id == palette.source) const Text('当前'),
                              const SizedBox(width: 8),
                              HyperlinkButton(
                                key: ValueKey('history-palette-${entry.id}'),
                                onPressed: () =>
                                    editPalette(entry.palette, saved: entry),
                                child: const Text('编辑'),
                              ),
                              Tooltip(
                                message: '删除配色',
                                child: IconButton(
                                  key: ValueKey('delete-palette-${entry.id}'),
                                  icon: const Icon(
                                    FluentIcons.delete,
                                    size: 16,
                                  ),
                                  onPressed: () => run(
                                    () => ref
                                        .read(paletteProvider.notifier)
                                        .deleteHistory(entry.id),
                                    success: '配色记录已删除',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Hero(
                            tag: 'palette-history-${entry.id}',
                            child: PalettePreview(palette: entry.palette),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
        ],
      );
    },
  );

  String _timestamp(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}';

  void setDarkMode(bool dark) => run(
    () => ref
        .read(appearanceProvider.notifier)
        .setMode(dark ? ThemeMode.dark : ThemeMode.light),
  );
}

class PaletteImportDialog extends ConsumerStatefulWidget {
  const PaletteImportDialog({
    super.key,
    required this.palette,
    required this.heroTag,
  });
  final AppPalette palette;
  final String heroTag;

  @override
  ConsumerState<PaletteImportDialog> createState() =>
      _PaletteImportDialogState();
}

class _PaletteImportDialogState extends ConsumerState<PaletteImportDialog> {
  late final input = TextEditingController(text: widget.palette.source);
  late AppPalette preview = widget.palette;
  String? error;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void validate(String value) {
    setState(() {
      try {
        preview = AppPalette.parse(value);
        error = null;
      } on FormatException catch (failure) {
        error = failure.message;
      }
    });
  }

  Future<void> openColorGenerator() async {
    try {
      await ref
          .read(browserLauncherProvider)
          .openSystem(Uri.https('colors.xiaoxiaodong.ai', '/generator'));
    } catch (failure) {
      if (!mounted) return;
      displayInfoBar(
        context,
        builder: (context, close) => InfoBar(
          title: const Text('无法打开配色网站'),
          content: Text(failure.toString()),
          severity: InfoBarSeverity.error,
          onClose: close,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.pop(context),
    },
    child: ScaffoldPage(
      content: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  key: const ValueKey('palette-editor-header'),
                  alignment: Alignment.centerLeft,
                  child: Tooltip(
                    message: '返回设置',
                    child: HyperlinkButton(
                      key: const ValueKey('palette-editor-back'),
                      onPressed: () => Navigator.pop(context),
                      style: ButtonStyle(
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        ),
                        foregroundColor: WidgetStatePropertyAll(
                          FluentTheme.of(context).typography.title!.color,
                        ),
                        textStyle: WidgetStatePropertyAll(
                          FluentTheme.of(context).typography.title!,
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(FluentIcons.back, size: 20),
                          SizedBox(width: 8),
                          Text('编辑配色'),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      key: const ValueKey('palette-editor-scroll'),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [_form()],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _form() => Column(
    key: const ValueKey('palette-editor-form'),
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('配色色值', key: ValueKey('palette-source-label')),
          HyperlinkButton(
            key: const ValueKey('palette-generator-link'),
            onPressed: openColorGenerator,
            child: const Text('快速复制颜色'),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Semantics(
        label: '配色色值',
        child: TextBox(
          key: const ValueKey('palette-source'),
          controller: input,
          minLines: 5,
          maxLines: 8,
          onChanged: validate,
        ),
      ),
      const SizedBox(height: 24),
      Hero(
        tag: widget.heroTag,
        child: PalettePreview(
          palette: preview,
          previewKey: const ValueKey('palette-preview'),
        ),
      ),
      if (error != null) ...[const SizedBox(height: 12), Text(error!)],
      const SizedBox(height: 24),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Button(
            onPressed: () {
              input.text = AppPalette.defaults.source;
              validate(input.text);
            },
            child: const Text('恢复默认'),
          ),
          Button(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('apply-palette'),
            onPressed: error == null
                ? () => Navigator.pop(context, preview)
                : null,
            child: const Text('应用'),
          ),
        ],
      ),
    ],
  );
}

class PalettePreview extends StatelessWidget {
  const PalettePreview({super.key, required this.palette, this.previewKey});
  final AppPalette palette;
  final Key? previewKey;

  @override
  Widget build(BuildContext context) => DefaultTextStyle(
    key: previewKey,
    style: FluentTheme.of(
      context,
    ).typography.body!.copyWith(fontFamily: 'Microsoft YaHei UI'),
    child: SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in palette.colors.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    key: ValueKey('palette-swatch-${entry.key}'),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: entry.value,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: FluentTheme.of(
                          context,
                        ).resources.controlStrokeColorDefault,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(entry.key),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _colorName(entry.value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SelectableText(
                    '#${entry.value.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                    style: const TextStyle(fontFamily: 'Consolas'),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  String _colorName(Color color) => switch (color.toARGB32()) {
    0xFFDFECD5 => '艾背绿',
    0xFF3A5F4B => '马尔斯绿',
    0xFF474B4C => '黄昏灰',
    0xFF207F4C => '薄荷绿',
    0xFFBA2F7B => '玫瑰紫',
    _ => '',
  };
}

class PaletteNameDialog extends StatefulWidget {
  const PaletteNameDialog({super.key});
  @override
  State<PaletteNameDialog> createState() => _PaletteNameDialogState();
}

class _PaletteNameDialogState extends State<PaletteNameDialog> {
  final name = TextEditingController();
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ContentDialog(
    title: const Text('保存配色'),
    content: InfoLabel(
      label: '名称',
      child: TextBox(
        key: const ValueKey('palette-name'),
        controller: name,
        autofocus: true,
        maxLength: 40,
        onChanged: (_) => setState(() {}),
      ),
    ),
    actions: [
      Button(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      FilledButton(
        key: const ValueKey('confirm-save-palette'),
        onPressed: name.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, name.text.trim()),
        child: const Text('保存'),
      ),
    ],
  );
}

class ProjectDraft {
  const ProjectDraft(
    this.name,
    this.directory,
    this.command,
    this.port,
    this.url,
  );
  final String name;
  final String directory;
  final String command;
  final int port;
  final String? url;
}

class FluentProjectDialog extends StatefulWidget {
  const FluentProjectDialog({super.key});

  @override
  State<FluentProjectDialog> createState() => _FluentProjectDialogState();
}

class _FluentProjectDialogState extends State<FluentProjectDialog> {
  final name = TextEditingController();
  final directory = TextEditingController();
  final command = TextEditingController();
  final port = TextEditingController(text: '3000');
  final url = TextEditingController();
  String? error;

  @override
  void dispose() {
    for (final field in [name, directory, command, port, url]) {
      field.dispose();
    }
    super.dispose();
  }

  void save() {
    final number = int.tryParse(port.text);
    final address = url.text.trim().isEmpty
        ? null
        : Uri.tryParse(url.text.trim());
    if (name.text.trim().isEmpty ||
        directory.text.trim().isEmpty ||
        command.text.trim().isEmpty ||
        number == null ||
        number < 1 ||
        number > 65535 ||
        (url.text.trim().isNotEmpty &&
            (address == null ||
                !['http', 'https'].contains(address.scheme) ||
                address.host.isEmpty))) {
      setState(() => error = '请填写名称、目录、命令和有效端口；预览地址需为 http/https URL。');
      return;
    }
    Navigator.pop(
      context,
      ProjectDraft(
        name.text.trim(),
        directory.text.trim(),
        command.text.trim(),
        number,
        address?.toString(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ContentDialog(
    constraints: const BoxConstraints(maxWidth: 560),
    title: const Text('添加项目'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final field in [
            ('项目名称', name),
            ('工作目录', directory),
            ('启动命令', command),
            ('端口', port),
            ('预览地址（可选）', url),
          ]) ...[
            InfoLabel(
              label: field.$1,
              child: TextBox(controller: field.$2),
            ),
            const SizedBox(height: 12),
          ],
          if (error != null)
            InfoBar(title: Text(error!), severity: InfoBarSeverity.error),
        ],
      ),
    ),
    actions: [
      Button(onPressed: () => Navigator.pop(context), child: const Text('取消')),
      FilledButton(onPressed: save, child: const Text('保存')),
    ],
  );
}
