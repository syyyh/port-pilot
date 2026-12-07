import 'package:flutter/foundation.dart';

@immutable
class PortService {
  const PortService({
    required this.addresses,
    required this.port,
    required this.pid,
    required this.processName,
    required this.commandLine,
    required this.lastChecked,
  });
  final List<String> addresses;
  final int port;
  final int pid;
  final String processName;
  final String commandLine;
  final DateTime lastChecked;
  String get id => '$port-$pid';
  String get displayHost => _preferredHost(addresses);
  String get addressLabel => addresses.join(', ');
  Uri get url => Uri(scheme: 'http', host: displayHost, port: port);
  bool get acceptsLanConnections => addresses.any((value) {
    if (value == '0.0.0.0' || value == '::') return true;
    if (value == '127.0.0.1' || value == '::1') return false;
    return value.isNotEmpty;
  });
  static String _preferredHost(List<String> addresses) {
    if (addresses.any((value) => value == '127.0.0.1' || value == '::1')) {
      return 'localhost';
    }
    if (addresses.any((value) => value == '0.0.0.0' || value == '::')) {
      return 'localhost';
    }
    final ipv4 = addresses.where((value) => !value.contains(':'));
    return ipv4.isNotEmpty ? ipv4.first : 'localhost';
  }
}

enum ProjectRuntimeStatus { stopped, starting, running, stopping, failed }

@immutable
class LaunchProject {
  const LaunchProject({
    required this.id,
    required this.name,
    required this.workingDirectory,
    required this.command,
    required this.port,
    this.previewUrl,
    this.status = ProjectRuntimeStatus.stopped,
    this.pid,
    this.error,
  });
  final String id;
  final String name;
  final String workingDirectory;
  final String command;
  final int port;
  final String? previewUrl;
  final ProjectRuntimeStatus status;
  final int? pid;
  final String? error;
  Uri get url {
    final custom = previewUrl?.trim();
    if (custom != null && custom.isNotEmpty) return Uri.parse(custom);
    return Uri.parse('http://localhost:$port');
  }

  LaunchProject copyWith({
    ProjectRuntimeStatus? status,
    int? pid,
    bool clearPid = false,
    String? error,
    bool clearError = false,
  }) => LaunchProject(
    id: id,
    name: name,
    workingDirectory: workingDirectory,
    command: command,
    port: port,
    previewUrl: previewUrl,
    status: status ?? this.status,
    pid: clearPid ? null : (pid ?? this.pid),
    error: clearError ? null : (error ?? this.error),
  );
}
