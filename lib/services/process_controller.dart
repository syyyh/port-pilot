import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/port_service.dart';

class ProcessActionException implements Exception {
  const ProcessActionException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ManagedProcess {
  ManagedProcess(this.process, this.output);
  final Process process;
  final StringBuffer output;
}

class ProcessController {
  final Map<String, ManagedProcess> _managed = {};

  Future<int> start(LaunchProject project) async {
    if (_managed.containsKey(project.id)) {
      throw const ProcessActionException('这个项目已经在运行。');
    }
    if (!await Directory(project.workingDirectory).exists()) {
      throw const ProcessActionException('工作目录不存在。');
    }
    try {
      final process = await Process.start(
        'cmd.exe',
        ['/d', '/s', '/c', project.command],
        workingDirectory: project.workingDirectory,
        runInShell: false,
      );
      final output = StringBuffer();
      process.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(output.write);
      process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(output.write);
      _managed[project.id] = ManagedProcess(process, output);
      unawaited(process.exitCode.then((_) => _managed.remove(project.id)));
      return process.pid;
    } on ProcessException catch (error) {
      throw ProcessActionException(error.message);
    }
  }

  Future<void> stopProject(String projectId) async {
    final managed = _managed[projectId];
    if (managed == null) return;
    final result = await Process.run('taskkill.exe', [
      '/PID',
      '${managed.process.pid}',
      '/T',
      '/F',
    ]);
    _managed.remove(projectId);
    if (result.exitCode != 0 && result.stderr.toString().trim().isNotEmpty) {
      throw ProcessActionException(result.stderr.toString().trim());
    }
  }

  Future<void> terminatePid(int pid) async {
    final result = await Process.run('taskkill.exe', ['/PID', '$pid', '/F']);
    if (result.exitCode != 0) {
      final message = result.stderr.toString().trim();
      throw ProcessActionException(message.isEmpty ? '无法结束进程 $pid。' : message);
    }
  }

  String outputFor(String projectId) =>
      _managed[projectId]?.output.toString() ?? '';
}
