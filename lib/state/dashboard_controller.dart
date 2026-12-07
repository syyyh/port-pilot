import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/port_service.dart';
import '../services/browser_launcher.dart';
import '../services/firewall_manager.dart';
import '../services/port_scanner.dart';
import '../services/process_controller.dart';

enum DashboardSection { overview, all, running, projects, settings }

class DashboardState {
  const DashboardState({
    this.services = const [],
    this.projects = const [],
    this.section = DashboardSection.overview,
    this.search = '',
    this.autoRefresh = true,
    this.isLoading = false,
    this.error,
    this.lastRefreshed,
    this.selectedServiceId,
    this.selectedServiceIds = const {},
    this.firewallStatuses = const {},
    this.firewallBusyPorts = const {},
    this.firewallErrors = const {},
  });

  final List<PortService> services;
  final List<LaunchProject> projects;
  final DashboardSection section;
  final String search;
  final bool autoRefresh;
  final bool isLoading;
  final String? error;
  final DateTime? lastRefreshed;
  final String? selectedServiceId;
  final Set<String> selectedServiceIds;
  final Map<int, FirewallPortStatus> firewallStatuses;
  final Set<int> firewallBusyPorts;
  final Map<int, String> firewallErrors;

  PortService? get selectedService {
    for (final service in services) {
      if (service.id == selectedServiceId) return service;
    }
    return null;
  }

  List<PortService> get filteredServices {
    final query = search.trim().toLowerCase();
    if (query.isEmpty) return services;
    return services.where((service) {
      return service.url.toString().toLowerCase().contains(query) ||
          service.processName.toLowerCase().contains(query) ||
          service.port.toString().contains(query) ||
          service.pid.toString().contains(query) ||
          service.commandLine.toLowerCase().contains(query) ||
          service.addressLabel.toLowerCase().contains(query);
    }).toList();
  }

  DashboardState copyWith({
    List<PortService>? services,
    List<LaunchProject>? projects,
    DashboardSection? section,
    String? search,
    bool? autoRefresh,
    bool? isLoading,
    String? error,
    bool clearError = false,
    DateTime? lastRefreshed,
    String? selectedServiceId,
    bool clearSelection = false,
    Set<String>? selectedServiceIds,
    Map<int, FirewallPortStatus>? firewallStatuses,
    Set<int>? firewallBusyPorts,
    Map<int, String>? firewallErrors,
  }) {
    return DashboardState(
      services: services ?? this.services,
      projects: projects ?? this.projects,
      section: section ?? this.section,
      search: search ?? this.search,
      autoRefresh: autoRefresh ?? this.autoRefresh,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      lastRefreshed: lastRefreshed ?? this.lastRefreshed,
      selectedServiceId: clearSelection
          ? null
          : (selectedServiceId ?? this.selectedServiceId),
      selectedServiceIds: selectedServiceIds ?? this.selectedServiceIds,
      firewallStatuses: firewallStatuses ?? this.firewallStatuses,
      firewallBusyPorts: firewallBusyPorts ?? this.firewallBusyPorts,
      firewallErrors: firewallErrors ?? this.firewallErrors,
    );
  }
}

final portScannerProvider = Provider<PortScanner>((ref) {
  final scanner = PortScanner();
  ref.onDispose(scanner.cancel);
  return scanner;
});
final processControllerProvider = Provider<ProcessController>(
  (ref) => ProcessController(),
);
final browserLauncherProvider = Provider<BrowserLauncher>(
  (ref) => const BrowserLauncher(),
);
final firewallManagerProvider = Provider<FirewallManager>(
  (ref) => const FirewallManager(),
);

final dashboardProvider = NotifierProvider<DashboardController, DashboardState>(
  DashboardController.new,
);
final dashboardClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class DashboardController extends Notifier<DashboardState> {
  Timer? _timer;
  bool _refreshing = false;
  bool _disposed = false;
  int _retrySeconds = 3;

  @override
  DashboardState build() {
    final scanner = ref.read(portScannerProvider);
    ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
      _timer = null;
      scanner.cancel();
    });
    Future.microtask(refresh);
    return const DashboardState(isLoading: true);
  }

  Future<void> refresh({bool silent = false}) async {
    if (_disposed || _refreshing) return;
    _refreshing = true;
    _timer?.cancel();
    if (!silent || state.services.isEmpty) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    try {
      final services = await ref.read(portScannerProvider).scan();
      if (_disposed) return;
      _retrySeconds = 3;
      final stillSelected = services.any(
        (item) => item.id == state.selectedServiceId,
      );
      final liveIds = services.map((item) => item.id).toSet();
      state = state.copyWith(
        services: services,
        selectedServiceIds: state.selectedServiceIds.intersection(liveIds),
        isLoading: false,
        lastRefreshed: ref.read(dashboardClockProvider)(),
        clearError: true,
        clearSelection: !stillSelected,
      );
    } catch (error) {
      if (_disposed) return;
      _retrySeconds = (_retrySeconds * 2).clamp(3, 30);
      state = state.copyWith(isLoading: false, error: error.toString());
    } finally {
      _refreshing = false;
      if (!_disposed) _scheduleRefresh();
    }
  }

  void _scheduleRefresh() {
    _timer?.cancel();
    if (!state.autoRefresh) return;
    _timer = Timer(Duration(seconds: _retrySeconds), () {
      unawaited(refresh(silent: true));
    });
  }

  void setSection(DashboardSection section) => state = state.copyWith(
    section: section,
    clearSelection:
        section != DashboardSection.all && section != DashboardSection.running,
  );
  void setSearch(String value) => state = state.copyWith(search: value);
  void setAutoRefresh(bool value) {
    state = state.copyWith(autoRefresh: value);
    _timer?.cancel();
    if (value && !_refreshing) _scheduleRefresh();
  }

  void selectService(PortService service) {
    state = state.copyWith(
      section: DashboardSection.all,
      selectedServiceId: service.id,
    );
    unawaited(inspectFirewall(service.port));
  }

  void clearSelection() => state = state.copyWith(clearSelection: true);

  void toggleServiceSelection(PortService service) {
    final selected = {...state.selectedServiceIds};
    if (!selected.add(service.id)) selected.remove(service.id);
    state = state.copyWith(selectedServiceIds: selected);
  }

  void toggleAllServices(List<PortService> services) {
    final ids = services.map((service) => service.id).toSet();
    final selected = {...state.selectedServiceIds};
    if (ids.isNotEmpty && selected.containsAll(ids)) {
      selected.removeAll(ids);
    } else {
      selected.addAll(ids);
    }
    state = state.copyWith(selectedServiceIds: selected);
  }

  void addProject({
    required String name,
    required String workingDirectory,
    required String command,
    required int port,
    String? previewUrl,
  }) {
    final project = LaunchProject(
      id: const Uuid().v4(),
      name: name,
      workingDirectory: workingDirectory,
      command: command,
      port: port,
      previewUrl: previewUrl,
    );
    state = state.copyWith(
      projects: [...state.projects, project],
      section: DashboardSection.projects,
    );
  }

  void removeProject(String id) {
    state = state.copyWith(
      projects: state.projects.where((item) => item.id != id).toList(),
    );
  }

  Future<void> startProject(String id) async {
    final project = _project(id);
    _replaceProject(
      project.copyWith(status: ProjectRuntimeStatus.starting, clearError: true),
    );
    try {
      final pid = await ref.read(processControllerProvider).start(project);
      _replaceProject(
        project.copyWith(
          status: ProjectRuntimeStatus.running,
          pid: pid,
          clearError: true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 650));
      await refresh(silent: true);
    } catch (error) {
      _replaceProject(
        project.copyWith(
          status: ProjectRuntimeStatus.failed,
          error: error.toString(),
          clearPid: true,
        ),
      );
      rethrow;
    }
  }

  Future<void> stopProject(String id) async {
    final project = _project(id);
    _replaceProject(project.copyWith(status: ProjectRuntimeStatus.stopping));
    try {
      await ref.read(processControllerProvider).stopProject(id);
      _replaceProject(
        project.copyWith(
          status: ProjectRuntimeStatus.stopped,
          clearPid: true,
          clearError: true,
        ),
      );
      await refresh(silent: true);
    } catch (error) {
      _replaceProject(
        project.copyWith(
          status: ProjectRuntimeStatus.failed,
          error: error.toString(),
        ),
      );
      rethrow;
    }
  }

  Future<void> restartProject(String id) async {
    final project = _project(id);
    if (project.status == ProjectRuntimeStatus.running) await stopProject(id);
    await startProject(id);
  }

  Future<void> terminateService(PortService service) async {
    await ref.read(processControllerProvider).terminatePid(service.pid);
    state = state.copyWith(clearSelection: true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await refresh(silent: true);
  }

  Future<void> inspectFirewall(int port) async {
    if (state.firewallBusyPorts.contains(port)) return;
    _setFirewallBusy(port, true);
    try {
      final status = await ref.read(firewallManagerProvider).inspect(port);
      final errors = {...state.firewallErrors}..remove(port);
      state = state.copyWith(
        firewallStatuses: {...state.firewallStatuses, port: status},
        firewallErrors: errors,
      );
    } catch (error) {
      state = state.copyWith(
        firewallErrors: {...state.firewallErrors, port: error.toString()},
      );
    } finally {
      _setFirewallBusy(port, false);
    }
  }

  Future<void> allowLanAccess(int port) async {
    _setFirewallBusy(port, true);
    try {
      await ref.read(firewallManagerProvider).allowLocalSubnet(port);
      final status = await ref.read(firewallManagerProvider).inspect(port);
      final errors = {...state.firewallErrors}..remove(port);
      state = state.copyWith(
        firewallStatuses: {...state.firewallStatuses, port: status},
        firewallErrors: errors,
      );
    } catch (error) {
      state = state.copyWith(
        firewallErrors: {...state.firewallErrors, port: error.toString()},
      );
      rethrow;
    } finally {
      _setFirewallBusy(port, false);
    }
  }

  Future<void> revokeLanAccess(int port) async {
    _setFirewallBusy(port, true);
    try {
      await ref.read(firewallManagerProvider).revokeManagedRule(port);
      final status = await ref.read(firewallManagerProvider).inspect(port);
      final errors = {...state.firewallErrors}..remove(port);
      state = state.copyWith(
        firewallStatuses: {...state.firewallStatuses, port: status},
        firewallErrors: errors,
      );
    } catch (error) {
      state = state.copyWith(
        firewallErrors: {...state.firewallErrors, port: error.toString()},
      );
      rethrow;
    } finally {
      _setFirewallBusy(port, false);
    }
  }

  Future<BatchTerminateResult> terminateSelectedServices() async {
    final selected = state.services
        .where((service) => state.selectedServiceIds.contains(service.id))
        .toList();
    final uniquePids = selected.map((service) => service.pid).toSet();
    var succeeded = 0;
    final failures = <int, String>{};
    for (final pid in uniquePids) {
      try {
        await ref.read(processControllerProvider).terminatePid(pid);
        succeeded++;
      } catch (error) {
        failures[pid] = error.toString();
      }
    }
    state = state.copyWith(selectedServiceIds: const {}, clearSelection: true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await refresh(silent: true);
    return BatchTerminateResult(
      selectedServices: selected.length,
      uniqueProcesses: uniquePids.length,
      succeeded: succeeded,
      failures: failures,
    );
  }

  Future<PreviewLaunchResult> preview(Uri url) =>
      ref.read(browserLauncherProvider).openAppWindow(url);
  Future<void> openBrowser(Uri url) =>
      ref.read(browserLauncherProvider).openSystem(url);

  Future<int> openAllServices() async {
    final urls = <String, Uri>{
      for (final service in state.services) service.url.toString(): service.url,
    }.values.toList();
    await ref.read(browserLauncherProvider).openAllInNewWindow(urls);
    return urls.length;
  }

  LaunchProject _project(String id) =>
      state.projects.firstWhere((item) => item.id == id);
  void _replaceProject(LaunchProject project) {
    state = state.copyWith(
      projects: [
        for (final item in state.projects)
          if (item.id == project.id) project else item,
      ],
    );
  }

  void _setFirewallBusy(int port, bool busy) {
    final ports = {...state.firewallBusyPorts};
    if (busy) {
      ports.add(port);
    } else {
      ports.remove(port);
    }
    state = state.copyWith(firewallBusyPorts: ports);
  }
}

class BatchTerminateResult {
  const BatchTerminateResult({
    required this.selectedServices,
    required this.uniqueProcesses,
    required this.succeeded,
    required this.failures,
  });

  final int selectedServices;
  final int uniqueProcesses;
  final int succeeded;
  final Map<int, String> failures;
}
