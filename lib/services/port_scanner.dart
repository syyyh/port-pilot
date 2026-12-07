import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/port_service.dart';
import 'process_text.dart';

class PortScanException implements Exception {
  const PortScanException(this.message);
  final String message;
  @override
  String toString() => message;
}

class PortScanner {
  PortScanner({Future<Process> Function()? startProcess})
    : _startProcess = startProcess ?? _startPowerShell;

  static const scanTimeout = Duration(seconds: 20);
  static const _channel = MethodChannel('port_pilot/scan_process');

  final Future<Process> Function() _startProcess;
  Process? _active;
  bool _activeExited = false;
  Future<List<PortService>>? _pending;
  bool _cancelled = false;

  static const _script = r'''
$ErrorActionPreference = 'Stop'
$OutputEncoding = [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$connections = @(Get-NetTCPConnection -State Listen)
$processes = @{}
$pids = @($connections.OwningProcess | Sort-Object -Unique)
if ($pids.Count -gt 0) {
  $filter = ($pids | ForEach-Object { "ProcessId = $_" }) -join ' OR '
  Get-CimInstance Win32_Process -Filter $filter | ForEach-Object {
    $processes[[int]$_.ProcessId] = @{ name = [string]$_.Name; commandLine = [string]$_.CommandLine }
  }
}
$connections | ForEach-Object {
  $info = $processes[[int]$_.OwningProcess]
  [pscustomobject]@{
    localAddress = [string]$_.LocalAddress
    localPort = [int]$_.LocalPort
    pid = [int]$_.OwningProcess
    processName = if ($info) { $info.name } else { 'Unknown process' }
    commandLine = if ($info) { $info.commandLine } else { '' }
  }
} | ConvertTo-Json -Depth 3 -Compress
''';

  Future<List<PortService>> scan({Duration timeout = scanTimeout}) {
    if (_cancelled) {
      return Future.error(const PortScanException('端口扫描已取消。'));
    }
    return _pending ??= _scan(timeout).whenComplete(() => _pending = null);
  }

  Future<List<PortService>> _scan(Duration timeout) async {
    if (!Platform.isWindows) {
      throw const PortScanException('PortPilot 当前仅支持 Windows。');
    }
    final process = await _startProcess();
    _active = process;
    _activeExited = false;
    final exitFuture = process.exitCode.then((code) {
      _activeExited = true;
      return code;
    });
    final stdoutFuture = collectProcessBytes(process.stdout);
    final stderrFuture = collectProcessBytes(process.stderr);
    final completed = Future.wait<Object>([
      exitFuture,
      stdoutFuture,
      stderrFuture,
    ]);
    completed.ignore();
    try {
      if (_cancelled) throw const PortScanException('端口扫描已取消。');
      await _channel.invokeMethod<void>('guard', process.pid);
      if (_cancelled) throw const PortScanException('端口扫描已取消。');
      final result = await completed.timeout(timeout);
      if (_cancelled) throw const PortScanException('端口扫描已取消。');
      final exitCode = result[0] as int;
      final stdout = decodeProcessBytes(result[1] as List<int>);
      final stderr = decodeProcessBytes(result[2] as List<int>);
      if (exitCode != 0) {
        final error = stderr.trim();
        throw PortScanException(error.isEmpty ? 'Windows 端口扫描失败。' : error);
      }
      return parse(stdout, checkedAt: DateTime.now());
    } on TimeoutException {
      throw const PortScanException('端口扫描超时，已终止 PowerShell 进程。');
    } finally {
      if (!_activeExited) process.kill();
      try {
        await _channel.invokeMethod<void>('release', process.pid);
      } finally {
        await exitFuture;
        await completed.catchError((Object _) => <Object>[]);
        if (identical(_active, process)) _active = null;
      }
    }
  }

  void cancel() {
    _cancelled = true;
    if (!_activeExited) _active?.kill();
  }

  static Future<Process> _startPowerShell() =>
      Process.start('powershell.exe', const [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        _script,
      ], mode: ProcessStartMode.normal);

  List<PortService> parse(String source, {DateTime? checkedAt}) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) return const [];
    final decoded = jsonDecode(trimmed);
    final rows = decoded is List ? decoded : [decoded];
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final value = Map<String, dynamic>.from(row);
      final processName = value['processName']?.toString().toLowerCase() ?? '';
      if (!processName.contains('node') && !processName.contains('python')) {
        continue;
      }
      final port = _toInt(value['localPort']);
      final pid = _toInt(value['pid']);
      groups.putIfAbsent('$port-$pid', () => []).add(value);
    }
    final timestamp = checkedAt ?? DateTime.now();
    final services = groups.values.map((group) {
      final first = group.first;
      final addresses =
          group
              .map((row) => row['localAddress']?.toString() ?? '')
              .where((value) => value.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
      final rawName = first['processName']?.toString().trim() ?? '';
      return PortService(
        addresses: addresses,
        port: _toInt(first['localPort']),
        pid: _toInt(first['pid']),
        processName: rawName.isEmpty ? '未知进程' : rawName,
        commandLine: first['commandLine']?.toString() ?? '',
        lastChecked: timestamp,
      );
    }).toList()..sort((a, b) => a.port.compareTo(b.port));
    return services;
  }

  int _toInt(Object? value) => value is int ? value : int.parse('$value');
}
