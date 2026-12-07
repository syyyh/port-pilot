import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:pub_semver/pub_semver.dart';

import '../core/app_info.dart';

class UpdateException implements Exception {
  const UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

class UpdateRelease {
  const UpdateRelease({
    required this.version,
    required this.notes,
    required this.url,
    required this.downloadUrl,
    required this.size,
    required this.sha256,
  });

  final Version version;
  final String notes;
  final Uri url;
  final Uri downloadUrl;
  final int size;
  final String sha256;

  factory UpdateRelease.fromJson(Map<String, dynamic> data) {
    try {
      final version = Version.parse(
        (data['tag_name'] as String).replaceFirst(RegExp(r'^v'), ''),
      );
      if (data['draft'] == true ||
          data['prerelease'] == true ||
          version.isPreRelease) {
        throw const UpdateException('更新源不是正式版本。');
      }
      final asset = (data['assets'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((item) => item['name'] == 'PortPilot.exe');
      final size = asset['size'] as int;
      final digest = asset['digest'] as String? ?? '';
      final download = Uri.parse(asset['browser_download_url'] as String);
      final url = Uri.parse(data['html_url'] as String);
      if (size <= 0 ||
          size > 256 * 1024 * 1024 ||
          !RegExp(r'^sha256:[0-9a-fA-F]{64}$').hasMatch(digest) ||
          download.scheme != 'https' ||
          download.host != 'github.com' ||
          download.userInfo.isNotEmpty ||
          download.hasPort ||
          !download.path.startsWith('/syyyh/port-pilot/releases/download/') ||
          url.scheme != 'https' ||
          url.host != 'github.com' ||
          !url.path.startsWith('/syyyh/port-pilot/releases/')) {
        throw const UpdateException('更新信息缺少有效的下载地址、大小或 SHA-256。');
      }
      return UpdateRelease(
        version: version,
        notes: data['body'] as String? ?? '',
        url: url,
        downloadUrl: download,
        size: size,
        sha256: digest.substring(7).toLowerCase(),
      );
    } on UpdateException {
      rethrow;
    } catch (_) {
      throw const UpdateException('无法读取版本信息，发布包需命名为 PortPilot.exe。');
    }
  }
}

class UpdateResponse {
  const UpdateResponse(this.status, this.length, this.body);
  final int status;
  final int length;
  final Stream<List<int>> body;
}

abstract class UpdateTransport {
  Future<UpdateResponse> get(Uri uri);
  void abort() => close();
  void close();
}

class HttpUpdateTransport implements UpdateTransport {
  static HttpClient _createClient() => HttpClient()
    ..findProxy = HttpClient.findProxyFromEnvironment
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 15)
    ..userAgent = 'PortPilot/${AppInfo.version}';
  HttpClient _client = _createClient();

  @override
  Future<UpdateResponse> get(Uri uri) async {
    var current = uri;
    for (var redirects = 0; redirects < 6; redirects++) {
      if (current.scheme != 'https' ||
          current.userInfo.isNotEmpty ||
          current.hasPort ||
          !const {
            'api.github.com',
            'github.com',
            'release-assets.githubusercontent.com',
            'objects.githubusercontent.com',
            'github-releases.githubusercontent.com',
          }.contains(current.host)) {
        throw const UpdateException('更新下载跳转到了不支持的地址。');
      }
      final request = await _client
          .getUrl(current)
          .timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.acceptHeader,
        current.host == 'api.github.com'
            ? 'application/vnd.github+json'
            : 'application/octet-stream',
      );
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (const [301, 302, 303, 307, 308].contains(response.statusCode)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>().timeout(const Duration(seconds: 15));
        if (location == null) throw const UpdateException('更新下载地址无效。');
        current = current.resolve(location);
        continue;
      }
      return UpdateResponse(
        response.statusCode,
        response.contentLength,
        response.timeout(const Duration(seconds: 30)),
      );
    }
    throw const UpdateException('更新下载跳转次数过多。');
  }

  @override
  void close() => _client.close(force: true);

  @override
  void abort() {
    _client.close(force: true);
    _client = _createClient();
  }
}

class DownloadedUpdate {
  const DownloadedUpdate(this.release, this.file);
  final UpdateRelease release;
  final File file;
}

class UpdateService {
  UpdateService({
    UpdateTransport? transport,
    Directory? cacheDirectory,
    this.checkTimeout = const Duration(seconds: 30),
    this.downloadTimeout = const Duration(minutes: 5),
  }) : _transport = transport ?? HttpUpdateTransport(),
       cacheDirectory =
           cacheDirectory ??
           Directory(
             '${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}/PortPilot/updates',
           );

  final UpdateTransport _transport;
  final Directory cacheDirectory;
  final Duration checkTimeout;
  final Duration downloadTimeout;
  bool _downloading = false;
  static final endpoint = Uri.https(
    'api.github.com',
    '/repos/syyyh/port-pilot/releases/latest',
  );

  bool get canInstall =>
      Platform.isWindows &&
      (Platform.environment['PORTPILOT_LAUNCHER_PATH'] ?? '').isNotEmpty &&
      (Platform.environment['PORTPILOT_UPDATE_HELPER'] ?? '').isNotEmpty &&
      int.tryParse(Platform.environment['PORTPILOT_LAUNCHER_PID'] ?? '') !=
          null;

  Future<UpdateRelease> check() => _check().timeout(
    checkTimeout,
    onTimeout: () {
      _transport.abort();
      throw const UpdateException('检查更新超时，请稍后重试。');
    },
  );

  Future<UpdateRelease> _check() async {
    final response = await _transport.get(endpoint);
    if (response.status != 200) {
      await response.body.drain<void>();
      throw UpdateException(
        response.status == 403 || response.status == 429
            ? 'GitHub 暂时限制请求，请稍后重试。'
            : '检查更新失败（HTTP ${response.status}）。',
      );
    }
    final bytes = <int>[];
    await for (final chunk in response.body) {
      if (bytes.length + chunk.length > 1024 * 1024) {
        throw const UpdateException('版本信息超过大小限制。');
      }
      bytes.addAll(chunk);
    }
    try {
      return UpdateRelease.fromJson(
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
      );
    } on UpdateException {
      rethrow;
    } catch (_) {
      throw const UpdateException('GitHub 返回的版本信息无效。');
    }
  }

  Future<DownloadedUpdate> download(
    UpdateRelease release,
    void Function(double) onProgress,
  ) async {
    if (_downloading) throw const UpdateException('正在下载更新。');
    _downloading = true;
    try {
      return await _download(release, onProgress).timeout(
        downloadTimeout,
        onTimeout: () {
          _transport.abort();
          throw const UpdateException('下载超时，请重试。');
        },
      );
    } finally {
      _downloading = false;
    }
  }

  Future<DownloadedUpdate> _download(
    UpdateRelease release,
    void Function(double) onProgress,
  ) async {
    Directory? folder;
    RandomAccessFile? output;
    try {
      await cacheDirectory.create(recursive: true);
      folder = await cacheDirectory.createTemp('package-');
      final partial = File('${folder.path}/PortPilot.exe.part');
      final response = await _transport.get(release.downloadUrl);
      if (response.status != 200 ||
          (response.length >= 0 && response.length != release.size)) {
        await response.body.drain<void>();
        throw const UpdateException('更新包下载失败或大小不符。');
      }
      output = await partial.open(mode: FileMode.write);
      var received = 0;
      final progressClock = Stopwatch()..start();
      await for (final chunk in response.body) {
        received += chunk.length;
        if (received > release.size) throw const UpdateException('更新包大小不符。');
        await output.writeFrom(chunk);
        if (progressClock.elapsedMilliseconds >= 80 ||
            received == release.size) {
          onProgress(received / release.size);
          progressClock.reset();
        }
      }
      await output.flush();
      await output.close();
      output = null;
      if (received != release.size ||
          (await sha256.bind(partial.openRead()).first).toString() !=
              release.sha256) {
        throw const UpdateException('更新包校验失败，请重新下载。');
      }
      final file = await partial.rename('${folder.path}/PortPilot.exe');
      return DownloadedUpdate(release, file);
    } catch (_) {
      if (output != null) await output.close();
      if (folder != null && await folder.exists()) {
        await folder.delete(recursive: true);
      }
      rethrow;
    }
  }

  Future<void> install(DownloadedUpdate update) async {
    if (!canInstall) throw const UpdateException('请使用单文件发布版，或从发布页手动更新。');
    final environment = Platform.environment;
    final helper = await File(
      environment['PORTPILOT_UPDATE_HELPER']!,
    ).copy('${update.file.parent.path}/PortPilot.UpdateHelper.exe');
    final handshake = File('${update.file.parent.path}/handoff.txt');
    if (await handshake.exists()) await handshake.delete();
    await Process.start(helper.path, [
      environment['PORTPILOT_LAUNCHER_PATH']!,
      environment['PORTPILOT_LAUNCHER_PID']!,
      '$pid',
      Platform.resolvedExecutable,
      update.file.path,
      update.release.sha256,
      update.release.version.toString(),
      handshake.path,
    ], mode: ProcessStartMode.detached);
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 10)) {
      if (await handshake.exists()) {
        final result = await handshake.readAsString();
        if (result == 'ready') return;
        if (result.startsWith('error:')) {
          throw UpdateException(result.substring(6));
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw const UpdateException('更新助手未响应，当前版本未替换。');
  }

  void close() => _transport.close();
}
