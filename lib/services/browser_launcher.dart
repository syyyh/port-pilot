import 'dart:io';

enum PreviewLaunchResult { appWindow, systemBrowser }

class BrowserLauncher {
  const BrowserLauncher();

  Future<void> openSystem(Uri url) async {
    if (!Platform.isWindows) {
      throw Exception('当前仅支持在 Windows 上打开系统浏览器。');
    }
    final result = await Process.run('explorer.exe', [url.toString()]);
    if (result.exitCode != 0) {
      throw Exception('没有可用于打开 $url 的浏览器。');
    }
  }

  Future<PreviewLaunchResult> openAppWindow(Uri url) async {
    for (final path in _browserCandidates()) {
      if (!await File(path).exists()) continue;
      try {
        await Process.start(path, ['--app=$url']);
        return PreviewLaunchResult.appWindow;
      } on ProcessException {
        continue;
      }
    }
    await openSystem(url);
    return PreviewLaunchResult.systemBrowser;
  }

  Future<void> openAllInNewWindow(Iterable<Uri> urls) async {
    final uniqueUrls = urls.map((url) => url.toString()).toSet().toList();
    if (uniqueUrls.isEmpty) return;
    for (final path in _browserCandidates()) {
      if (!await File(path).exists()) continue;
      try {
        await Process.start(path, ['--new-window', ...uniqueUrls]);
        return;
      } on ProcessException {
        continue;
      }
    }
    throw Exception('未找到 Edge 或 Chrome，无法在新窗口中批量打开端口。');
  }

  Iterable<String> _browserCandidates() sync* {
    final programFiles = Platform.environment['PROGRAMFILES'];
    final programFilesX86 = Platform.environment['PROGRAMFILES(X86)'];
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (programFilesX86 != null) {
      yield '$programFilesX86\\Microsoft\\Edge\\Application\\msedge.exe';
    }
    if (programFiles != null) {
      yield '$programFiles\\Microsoft\\Edge\\Application\\msedge.exe';
      yield '$programFiles\\Google\\Chrome\\Application\\chrome.exe';
    }
    if (localAppData != null) {
      yield '$localAppData\\Microsoft\\Edge\\Application\\msedge.exe';
      yield '$localAppData\\Google\\Chrome\\Application\\chrome.exe';
    }
  }
}
