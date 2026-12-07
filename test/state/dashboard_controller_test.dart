import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:port_pilot/models/port_service.dart';
import 'package:port_pilot/services/browser_launcher.dart';
import 'package:port_pilot/services/firewall_manager.dart';
import 'package:port_pilot/services/port_scanner.dart';
import 'package:port_pilot/services/process_controller.dart';
import 'package:port_pilot/state/dashboard_controller.dart';

class _Scanner extends PortScanner {
  _Scanner();

  @override
  Future<List<PortService>> scan({
    Duration timeout = PortScanner.scanTimeout,
  }) async {
    final now = DateTime(2026, 8, 21);
    return [
      PortService(
        addresses: const ['0.0.0.0'],
        port: 3000,
        pid: 10,
        processName: 'node.exe',
        commandLine: 'node a.js',
        lastChecked: now,
      ),
      PortService(
        addresses: const ['127.0.0.1'],
        port: 3000,
        pid: 11,
        processName: 'node.exe',
        commandLine: 'node b.js',
        lastChecked: now,
      ),
      PortService(
        addresses: const ['127.0.0.1'],
        port: 8000,
        pid: 12,
        processName: 'python.exe',
        commandLine: 'python app.py',
        lastChecked: now,
      ),
    ];
  }
}

class _Browser extends BrowserLauncher {
  final opened = <Uri>[];

  @override
  Future<void> openAllInNewWindow(Iterable<Uri> urls) async {
    opened.addAll(urls);
  }
}

class _DuplicatePidScanner extends PortScanner {
  _DuplicatePidScanner();

  @override
  Future<List<PortService>> scan({
    Duration timeout = PortScanner.scanTimeout,
  }) async {
    final now = DateTime(2026, 8, 21);
    return [
      PortService(
        addresses: const ['127.0.0.1'],
        port: 3000,
        pid: 20,
        processName: 'node.exe',
        commandLine: 'node server.js',
        lastChecked: now,
      ),
      PortService(
        addresses: const ['127.0.0.1'],
        port: 3001,
        pid: 20,
        processName: 'node.exe',
        commandLine: 'node server.js',
        lastChecked: now,
      ),
    ];
  }
}

class _ProcessController extends ProcessController {
  final terminatedPids = <int>[];

  @override
  Future<void> terminatePid(int pid) async {
    terminatedPids.add(pid);
  }
}

class _SlowScanner extends PortScanner {
  _SlowScanner();

  final calls = <int>[];
  final _gate = Completer<void>();

  @override
  Future<List<PortService>> scan({
    Duration timeout = PortScanner.scanTimeout,
  }) async {
    calls.add(calls.length + 1);
    await _gate.future;
    return const <PortService>[];
  }

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }
}

class _ControlledScanner extends PortScanner {
  int calls = 0;
  int cancellations = 0;
  final pending = <Completer<List<PortService>>>[];

  @override
  Future<List<PortService>> scan({
    Duration timeout = PortScanner.scanTimeout,
  }) async {
    calls++;
    if (calls == 1) return _Scanner().scan();
    final completion = Completer<List<PortService>>();
    pending.add(completion);
    return completion.future;
  }

  @override
  void cancel() {
    cancellations++;
    for (final completion in pending) {
      if (!completion.isCompleted) completion.complete(const []);
    }
    super.cancel();
  }
}

class _FirewallManager extends FirewallManager {
  bool allowed = false;
  final allowedPorts = <int>[];
  final revokedPorts = <int>[];

  @override
  Future<FirewallPortStatus> inspect(int port) async => FirewallPortStatus(
    port: port,
    rules: allowed
        ? [
            FirewallRuleInfo(
              name: '${FirewallManager.rulePrefix} $port',
              remoteAddresses: 'LocalSubnet',
              managed: true,
            ),
          ]
        : const [],
    lanAddresses: const ['192.168.0.25'],
  );

  @override
  Future<void> allowLocalSubnet(int port) async {
    allowed = true;
    allowedPorts.add(port);
  }

  @override
  Future<void> revokeManagedRule(int port) async {
    allowed = false;
    revokedPorts.add(port);
  }
}

void main() {
  testWidgets('silent scans with existing services never overlap', (
    tester,
  ) async {
    final scanner = _ControlledScanner();
    final container = ProviderContainer(
      overrides: [portScannerProvider.overrideWithValue(scanner)],
    );
    addTearDown(container.dispose);
    final controller = container.read(dashboardProvider.notifier);
    await tester.pump();
    expect(container.read(dashboardProvider).services, isNotEmpty);

    await tester.pump(const Duration(seconds: 3));
    expect(scanner.calls, 2);
    expect(container.read(dashboardProvider).isLoading, isFalse);
    await tester.pump(const Duration(seconds: 12));
    await controller.refresh();
    await controller.refresh(silent: true);
    expect(scanner.calls, 2);

    scanner.pending.single.complete(await _Scanner().scan());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2999));
    expect(scanner.calls, 2);
    await tester.pump(const Duration(milliseconds: 1));
    expect(scanner.calls, 3);
  });

  testWidgets('failed scans release the lock and can be retried', (
    tester,
  ) async {
    final scanner = _ControlledScanner();
    final container = ProviderContainer(
      overrides: [portScannerProvider.overrideWithValue(scanner)],
    );
    addTearDown(container.dispose);
    final controller = container.read(dashboardProvider.notifier);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    scanner.pending.single.completeError(const PortScanException('timeout'));
    await tester.pump();
    expect(container.read(dashboardProvider).error, 'timeout');
    final retry = controller.refresh(silent: true);
    expect(scanner.calls, 3);
    scanner.pending.last.complete(await _Scanner().scan());
    await tester.pump();
    await retry;
    expect(container.read(dashboardProvider).error, isNull);
    controller.setAutoRefresh(false);
  });

  testWidgets('automatic retries back off and reset after success', (
    tester,
  ) async {
    final scanner = _ControlledScanner();
    final container = ProviderContainer(
      overrides: [portScannerProvider.overrideWithValue(scanner)],
    );
    addTearDown(container.dispose);
    container.read(dashboardProvider);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    scanner.pending.last.completeError(const PortScanException('timeout'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(scanner.calls, 2);
    await tester.pump(const Duration(seconds: 3));
    expect(scanner.calls, 3);
    scanner.pending.last.completeError(const PortScanException('timeout'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 11));
    expect(scanner.calls, 3);
    await tester.pump(const Duration(seconds: 1));
    expect(scanner.calls, 4);
    scanner.pending.last.complete(await _Scanner().scan());
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(scanner.calls, 5);
  });

  testWidgets('disabling auto refresh stops scheduling and can resume', (
    tester,
  ) async {
    final scanner = _ControlledScanner();
    final container = ProviderContainer(
      overrides: [portScannerProvider.overrideWithValue(scanner)],
    );
    addTearDown(container.dispose);
    final controller = container.read(dashboardProvider.notifier);
    await tester.pump();
    controller.setAutoRefresh(false);
    await tester.pump(const Duration(seconds: 30));
    expect(scanner.calls, 1);
    controller.setAutoRefresh(true);
    await tester.pump(const Duration(seconds: 3));
    expect(scanner.calls, 2);
    controller.setAutoRefresh(false);
    scanner.pending.single.complete(const []);
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(scanner.calls, 2);
  });

  testWidgets('disposing cancels an active scan without later state writes', (
    tester,
  ) async {
    final scanner = _ControlledScanner();
    final container = ProviderContainer(
      overrides: [portScannerProvider.overrideWithValue(scanner)],
    );
    container.read(dashboardProvider);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(scanner.calls, 2);
    container.dispose();
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(scanner.cancellations, greaterThanOrEqualTo(1));
    expect(scanner.calls, 2);
  });

  test('never starts a second scan while one is still running', () async {
    final scanner = _SlowScanner();
    final container = ProviderContainer(
      overrides: [portScannerProvider.overrideWithValue(scanner)],
    );
    addTearDown(container.dispose);

    final controller = container.read(dashboardProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    expect(scanner.calls, hasLength(1));

    unawaited(controller.refresh(silent: true));
    unawaited(controller.refresh(silent: true));
    await Future<void>.delayed(Duration.zero);
    expect(scanner.calls, hasLength(1), reason: '重叠刷新应被互斥位挡住');

    scanner.release();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    unawaited(controller.refresh(silent: true));
    await Future<void>.delayed(Duration.zero);
    expect(scanner.calls, hasLength(2), reason: '上一轮结束后应能再次扫描');
  });

  test('opens every unique service URL in one batch', () async {
    final browser = _Browser();
    final container = ProviderContainer(
      overrides: [
        portScannerProvider.overrideWithValue(_Scanner()),
        browserLauncherProvider.overrideWithValue(browser),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(dashboardProvider.notifier);
    await controller.refresh();
    final count = await controller.openAllServices();

    expect(count, 2);
    expect(browser.opened.map((url) => url.toString()), [
      'http://localhost:3000',
      'http://localhost:8000',
    ]);
  });

  test('select all and batch stop terminate each PID once', () async {
    final processes = _ProcessController();
    final container = ProviderContainer(
      overrides: [
        portScannerProvider.overrideWithValue(_DuplicatePidScanner()),
        processControllerProvider.overrideWithValue(processes),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(dashboardProvider.notifier);
    await controller.refresh();
    controller.toggleAllServices(container.read(dashboardProvider).services);
    expect(container.read(dashboardProvider).selectedServiceIds, hasLength(2));

    final result = await controller.terminateSelectedServices();

    expect(processes.terminatedPids, [20]);
    expect(result.selectedServices, 2);
    expect(result.uniqueProcesses, 1);
    expect(result.succeeded, 1);
    expect(container.read(dashboardProvider).selectedServiceIds, isEmpty);
  });

  test('allows and revokes LAN access for a selected port', () async {
    final firewall = _FirewallManager();
    final container = ProviderContainer(
      overrides: [
        portScannerProvider.overrideWithValue(_Scanner()),
        firewallManagerProvider.overrideWithValue(firewall),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(dashboardProvider.notifier);
    await controller.refresh();

    await controller.allowLanAccess(3000);
    expect(firewall.allowedPorts, [3000]);
    expect(
      container.read(dashboardProvider).firewallStatuses[3000]?.isManaged,
      isTrue,
    );

    await controller.revokeLanAccess(3000);
    expect(firewall.revokedPorts, [3000]);
    expect(
      container.read(dashboardProvider).firewallStatuses[3000]?.isAllowed,
      isFalse,
    );
  });
}
