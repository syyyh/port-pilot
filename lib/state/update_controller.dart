import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pub_semver/pub_semver.dart';

import '../core/app_info.dart';
import '../services/update_service.dart';

enum UpdatePhase {
  idle,
  checking,
  current,
  available,
  downloading,
  ready,
  installing,
  failed,
}

class UpdateState {
  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.release,
    this.download,
    this.progress = 0,
    this.error,
  });
  final UpdatePhase phase;
  final UpdateRelease? release;
  final DownloadedUpdate? download;
  final double progress;
  final String? error;
  bool get busy => const {
    UpdatePhase.checking,
    UpdatePhase.downloading,
    UpdatePhase.installing,
  }.contains(phase);
}

class UpdatePreferences {
  const UpdatePreferences({
    this.checkOnStartup = true,
    this.muteReminders = false,
  });
  final bool checkOnStartup;
  final bool muteReminders;
}

class UpdatePreferenceStore {
  UpdatePreferenceStore({File? file})
    : file =
          file ??
          File(
            '${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}/PortPilot/updates.json',
          );
  final File file;
  Future<void> _pending = Future.value();
  Future<UpdatePreferences> load() async {
    try {
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return UpdatePreferences(
        checkOnStartup: data['checkOnStartup'] as bool? ?? true,
        muteReminders: data['muteReminders'] as bool? ?? false,
      );
    } catch (_) {
      return const UpdatePreferences();
    }
  }

  Future<void> save(UpdatePreferences value) {
    final operation = _pending.catchError((Object _) {}).then((_) async {
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({
          'checkOnStartup': value.checkOnStartup,
          'muteReminders': value.muteReminders,
        }),
        flush: true,
      );
      await temporary.rename(file.path);
    });
    _pending = operation;
    return operation;
  }
}

final updateServiceProvider = Provider<UpdateService>((ref) {
  final service = UpdateService();
  ref.onDispose(service.close);
  return service;
});
final updatePreferenceStoreProvider = Provider<UpdatePreferenceStore>(
  (ref) => UpdatePreferenceStore(),
);
final initialUpdatePreferenceProvider = Provider<UpdatePreferences>(
  (ref) => const UpdatePreferences(),
);
final updatePreferenceProvider =
    NotifierProvider<UpdatePreference, UpdatePreferences>(UpdatePreference.new);

class UpdatePreference extends Notifier<UpdatePreferences> {
  @override
  UpdatePreferences build() => ref.read(initialUpdatePreferenceProvider);
  Future<void> setEnabled(bool enabled) async {
    final updated = UpdatePreferences(
      checkOnStartup: enabled,
      muteReminders: state.muteReminders,
    );
    await _save(updated);
  }

  Future<void> setMuted(bool muted) async {
    final updated = UpdatePreferences(
      checkOnStartup: state.checkOnStartup,
      muteReminders: muted,
    );
    await _save(updated);
  }

  Future<void> _save(UpdatePreferences updated) async {
    final previous = state;
    state = updated;
    try {
      await ref.read(updatePreferenceStoreProvider).save(updated);
    } catch (_) {
      if (identical(state, updated)) state = previous;
      rethrow;
    }
  }
}

final updateProvider = NotifierProvider<UpdateController, UpdateState>(
  UpdateController.new,
);

class UpdateController extends Notifier<UpdateState> {
  bool _disposed = false;
  bool _startupChecked = false;
  Object? _downloadToken;
  @override
  UpdateState build() {
    ref.onDispose(() => _disposed = true);
    return const UpdateState();
  }

  Future<void> check({bool automatic = false}) async {
    if (_disposed || state.busy || state.phase == UpdatePhase.ready) return;
    if (automatic) {
      if (_startupChecked ||
          !ref.read(updatePreferenceProvider).checkOnStartup) {
        return;
      }
      _startupChecked = true;
    }
    state = const UpdateState(phase: UpdatePhase.checking);
    try {
      final release = await ref.read(updateServiceProvider).check();
      if (_disposed) return;
      state = UpdateState(
        phase: release.version > Version.parse(AppInfo.version)
            ? UpdatePhase.available
            : UpdatePhase.current,
        release: release,
      );
    } catch (error) {
      if (!_disposed) {
        state = UpdateState(phase: UpdatePhase.failed, error: '$error');
      }
    }
  }

  Future<void> download() async {
    if (_disposed || state.busy || state.release == null) return;
    final release = state.release!;
    final token = Object();
    _downloadToken = token;
    state = UpdateState(phase: UpdatePhase.downloading, release: release);
    try {
      final download = await ref.read(updateServiceProvider).download(release, (
        progress,
      ) {
        if (!_disposed && identical(_downloadToken, token)) {
          state = UpdateState(
            phase: UpdatePhase.downloading,
            release: release,
            progress: progress,
          );
        }
      });
      if (!_disposed) {
        state = UpdateState(
          phase: UpdatePhase.ready,
          release: release,
          download: download,
          progress: 1,
        );
      }
    } catch (error) {
      if (!_disposed) {
        state = UpdateState(
          phase: UpdatePhase.failed,
          release: release,
          error: '$error',
        );
      }
    } finally {
      if (identical(_downloadToken, token)) _downloadToken = null;
    }
  }

  Future<void> install() async {
    if (_disposed || state.busy || state.download == null) return;
    final download = state.download!;
    state = UpdateState(
      phase: UpdatePhase.installing,
      release: download.release,
      download: download,
    );
    try {
      await ref.read(updateServiceProvider).install(download);
    } catch (error) {
      if (!_disposed) {
        state = UpdateState(
          phase: UpdatePhase.ready,
          release: download.release,
          download: download,
          error: '$error',
        );
      }
    }
  }
}
