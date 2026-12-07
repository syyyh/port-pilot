import 'dart:convert';
import 'dart:io';

import 'process_text.dart';

class FirewallActionException implements Exception {
  const FirewallActionException(this.message);

  final String message;

  @override
  String toString() => message;
}

class FirewallRuleInfo {
  const FirewallRuleInfo({
    required this.name,
    required this.remoteAddresses,
    required this.managed,
  });

  final String name;
  final String remoteAddresses;
  final bool managed;
}

class FirewallPortStatus {
  const FirewallPortStatus({
    required this.port,
    required this.rules,
    required this.lanAddresses,
  });

  final int port;
  final List<FirewallRuleInfo> rules;
  final List<String> lanAddresses;

  bool get isAllowed => rules.isNotEmpty;
  bool get isManaged => rules.any((rule) => rule.managed);
  bool get hasBroadRule => rules.any((rule) {
    final remote = rule.remoteAddresses.trim().toLowerCase();
    return remote == '*' || remote == 'any';
  });

  String? get preferredLanAddress =>
      lanAddresses.isEmpty ? null : lanAddresses.first;

  Uri? get lanUrl {
    final address = preferredLanAddress;
    return address == null
        ? null
        : Uri(scheme: 'http', host: address, port: port);
  }
}

class FirewallManager {
  const FirewallManager();

  static const rulePrefix = 'PortPilot LAN TCP';

  static const _inspectScript = r'''
$ErrorActionPreference = 'Stop'
$OutputEncoding = [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$portValue = [int]$env:PORTPILOT_PORT
$managedName = "PortPilot LAN TCP $portValue"

function Test-PortMatch([string]$ports, [int]$target) {
  if ([string]::IsNullOrWhiteSpace($ports) -or $ports -eq '*' -or $ports -eq 'Any') { return $true }
  foreach ($part in $ports.Split(',')) {
    $value = $part.Trim()
    if ($value -match '^(\d+)-(\d+)$') {
      if ($target -ge [int]$Matches[1] -and $target -le [int]$Matches[2]) { return $true }
    } elseif ($value -match '^\d+$' -and [int]$value -eq $target) {
      return $true
    }
  }
  return $false
}

$policy = New-Object -ComObject HNetCfg.FwPolicy2
$rules = @(
  $policy.Rules | Where-Object {
    $_.Enabled -and
    $_.Direction -eq 1 -and
    $_.Action -eq 1 -and
    $_.Protocol -eq 6 -and
    (([int]$_.Profiles -band 2) -ne 0) -and
    [string]::IsNullOrWhiteSpace([string]$_.ApplicationName) -and
    [string]::IsNullOrWhiteSpace([string]$_.ServiceName) -and
    (Test-PortMatch ([string]$_.LocalPorts) $portValue)
  } | ForEach-Object {
    [pscustomobject]@{
      name = [string]$_.Name
      remoteAddresses = [string]$_.RemoteAddresses
      managed = ([string]$_.Name -eq $managedName)
    }
  }
)

$lanAddresses = @(
  Get-NetIPConfiguration | Where-Object {
    $_.NetAdapter.Status -eq 'Up' -and $_.IPv4DefaultGateway
  } | ForEach-Object {
    $_.IPv4Address | Where-Object {
      $_.IPAddress -and $_.IPAddress -notlike '169.254.*' -and $_.IPAddress -ne '127.0.0.1'
    } | ForEach-Object { [string]$_.IPAddress }
  } | Sort-Object -Unique
)

[pscustomobject]@{
  port = $portValue
  rules = $rules
  lanAddresses = $lanAddresses
} | ConvertTo-Json -Depth 4 -Compress
''';

  Future<FirewallPortStatus> inspect(int port) async {
    _validatePort(port);
    if (!Platform.isWindows) {
      throw const FirewallActionException('防火墙管理当前仅支持 Windows。');
    }
    final process = await Process.start(
      'powershell.exe',
      const [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        _inspectScript,
      ],
      environment: {'PORTPILOT_PORT': '$port'},
      includeParentEnvironment: true,
    );
    final stdoutFuture = collectProcessBytes(process.stdout);
    final stderrFuture = collectProcessBytes(process.stderr);
    final exitCode = await process.exitCode;
    final stdout = decodeProcessBytes(await stdoutFuture);
    final stderr = decodeProcessBytes(await stderrFuture).trim();
    if (exitCode != 0) {
      throw FirewallActionException(
        stderr.isEmpty ? '无法读取 Windows 防火墙状态。' : stderr,
      );
    }
    return parseStatus(stdout, port: port);
  }

  Future<void> allowLocalSubnet(int port) async {
    _validatePort(port);
    final ruleName = '$rulePrefix $port';
    final command =
        '''
\$ErrorActionPreference = 'Stop'
Get-NetFirewallRule -DisplayName '$ruleName' -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction Stop
New-NetFirewallRule -DisplayName '$ruleName' -Group 'PortPilot' -Description 'PortPilot managed LAN access for TCP $port' -Direction Inbound -Action Allow -Protocol TCP -LocalPort $port -Profile Private -RemoteAddress LocalSubnet -ErrorAction Stop | Out-Null
''';
    await _runElevated(command, action: '放行端口 $port');
  }

  Future<void> revokeManagedRule(int port) async {
    _validatePort(port);
    final ruleName = '$rulePrefix $port';
    final command =
        '''
\$ErrorActionPreference = 'Stop'
Get-NetFirewallRule -DisplayName '$ruleName' -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction Stop
''';
    await _runElevated(command, action: '撤销端口 $port 的放行');
  }

  FirewallPortStatus parseStatus(String source, {required int port}) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) {
      throw const FirewallActionException('防火墙状态命令没有返回结果。');
    }
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) {
      throw const FirewallActionException('防火墙状态格式无效。');
    }
    final data = Map<String, dynamic>.from(decoded);
    final rawRules = data['rules'];
    final rawAddresses = data['lanAddresses'];
    return FirewallPortStatus(
      port: port,
      rules: _asList(rawRules).whereType<Map>().map((value) {
        final rule = Map<String, dynamic>.from(value);
        return FirewallRuleInfo(
          name: rule['name']?.toString() ?? '未命名规则',
          remoteAddresses: rule['remoteAddresses']?.toString() ?? '',
          managed: rule['managed'] == true,
        );
      }).toList(),
      lanAddresses: _asList(rawAddresses)
          .map((value) => value.toString())
          .where((value) => value.isNotEmpty)
          .toList(),
    );
  }

  Future<void> _runElevated(String command, {required String action}) async {
    if (!Platform.isWindows) {
      throw const FirewallActionException('防火墙管理当前仅支持 Windows。');
    }
    final encoded = base64Encode(_utf16Le(command));
    const launcher = r'''
$ErrorActionPreference = 'Stop'
try {
  $process = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', $env:PORTPILOT_ELEVATED_COMMAND) -Wait -PassThru
  exit $process.ExitCode
} catch {
  [Console]::Error.Write($_.Exception.Message)
  exit 1223
}
''';
    final result = await Process.run(
      'powershell.exe',
      const [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        launcher,
      ],
      environment: {'PORTPILOT_ELEVATED_COMMAND': encoded},
      includeParentEnvironment: true,
    );
    if (result.exitCode == 0) return;
    final message = result.stderr.toString().trim();
    if (result.exitCode == 1223 || message.contains('canceled')) {
      throw const FirewallActionException('管理员授权已取消，未修改防火墙。');
    }
    throw FirewallActionException(
      message.isEmpty ? '$action失败（代码 ${result.exitCode}）。' : message,
    );
  }

  static List<Object?> _asList(Object? value) {
    if (value == null) return const [];
    return value is List ? value : [value];
  }

  static List<int> _utf16Le(String value) {
    final bytes = <int>[];
    for (final codeUnit in value.codeUnits) {
      bytes
        ..add(codeUnit & 0xff)
        ..add(codeUnit >> 8);
    }
    return bytes;
  }

  static void _validatePort(int port) {
    if (port < 1 || port > 65535) {
      throw const FirewallActionException('端口必须在 1 到 65535 之间。');
    }
  }
}
