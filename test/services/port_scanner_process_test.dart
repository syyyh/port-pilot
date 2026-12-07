import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:port_pilot/services/port_scanner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('port_pilot/scan_process');
  final guarded = <int>[];
  final released = <int>[];

  setUp(() {
    guarded.clear();
    released.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'guard') guarded.add(call.arguments as int);
          if (call.method == 'release') released.add(call.arguments as int);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<Process> startBlocked() => Process.start('powershell.exe', const [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    'Start-Sleep -Seconds 60',
  ]);

  test(
    'timeout kills the owned process before returning and releases its guard',
    () async {
      final process = await startBlocked();
      addTearDown(() => process.kill());
      final scanner = PortScanner(startProcess: () async => process);
      await expectLater(
        scanner.scan(timeout: const Duration(milliseconds: 200)),
        throwsA(
          isA<PortScanException>().having(
            (error) => error.message,
            'message',
            contains('超时'),
          ),
        ),
      );
      expect(
        await process.exitCode.timeout(const Duration(seconds: 5)),
        isNot(0),
      );
      expect(guarded, [process.pid]);
      expect(released, [process.pid]);
    },
    skip: !Platform.isWindows,
  );

  test('concurrent callers share one process', () async {
    var starts = 0;
    final process = await startBlocked();
    addTearDown(() => process.kill());
    final scanner = PortScanner(
      startProcess: () async {
        starts++;
        return process;
      },
    );
    final first = scanner.scan(timeout: const Duration(milliseconds: 200));
    final second = scanner.scan();
    expect(identical(first, second), isTrue);
    await expectLater(first, throwsA(isA<PortScanException>()));
    expect(starts, 1);
  }, skip: !Platform.isWindows);

  test('a fresh process can run after timeout cleanup', () async {
    var starts = 0;
    final processes = <Process>[];
    addTearDown(() {
      for (final process in processes) {
        process.kill();
      }
    });
    final scanner = PortScanner(
      startProcess: () async {
        starts++;
        final process = starts == 1
            ? await startBlocked()
            : await Process.start('powershell.exe', const [
                '-NoProfile',
                '-NonInteractive',
                '-Command',
                "[Console]::Out.Write('[]')",
              ]);
        processes.add(process);
        return process;
      },
    );
    await expectLater(
      scanner.scan(timeout: const Duration(milliseconds: 200)),
      throwsA(isA<PortScanException>()),
    );
    expect(await scanner.scan(), isEmpty);
    expect(starts, 2);
    expect(guarded, processes.map((process) => process.pid));
    expect(released, guarded);
  }, skip: !Platform.isWindows);

  test(
    'cancel also kills a process whose start completes after disposal',
    () async {
      final starting = Completer<Process>();
      final scanner = PortScanner(startProcess: () => starting.future);
      final scan = scanner.scan();
      final assertion = expectLater(scan, throwsA(isA<PortScanException>()));
      scanner.cancel();
      final process = await startBlocked();
      addTearDown(() => process.kill());
      starting.complete(process);
      await assertion;
      expect(
        await process.exitCode.timeout(const Duration(seconds: 5)),
        isNot(0),
      );
      await expectLater(scanner.scan(), throwsA(isA<PortScanException>()));
      expect(guarded, isEmpty);
    },
    skip: !Platform.isWindows,
  );

  test('cancel terminates an active scan', () async {
    final process = await startBlocked();
    addTearDown(() => process.kill());
    final scanner = PortScanner(startProcess: () async => process);
    final scan = scanner.scan();
    final assertion = expectLater(scan, throwsA(isA<PortScanException>()));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    scanner.cancel();
    await assertion;
    expect(
      await process.exitCode.timeout(const Duration(seconds: 5)),
      isNot(0),
    );
  }, skip: !Platform.isWindows);

  test(
    'guard failure stops the process instead of scanning unprotected',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'guard') {
              throw PlatformException(code: 'scan_guard_failed');
            }
            return null;
          });
      final process = await startBlocked();
      addTearDown(() => process.kill());
      final scanner = PortScanner(startProcess: () async => process);
      await expectLater(scanner.scan(), throwsA(isA<PlatformException>()));
      expect(
        await process.exitCode.timeout(const Duration(seconds: 5)),
        isNot(0),
      );
    },
    skip: !Platform.isWindows,
  );
}
