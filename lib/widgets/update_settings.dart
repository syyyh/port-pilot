import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/update_controller.dart';
import '../state/dashboard_controller.dart';
import 'setting_row.dart';

class UpdateSettings extends ConsumerWidget {
  const UpdateSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateProvider);
    final controller = ref.read(updateProvider.notifier);
    final installable = ref.read(updateServiceProvider).canInstall;
    final available =
        state.release != null &&
        state.phase != UpdatePhase.current &&
        state.phase != UpdatePhase.checking;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingRow(
          label: '启动时检查更新',
          control: ToggleSwitch(
            key: const ValueKey('startup-update-check'),
            checked: ref.watch(updatePreferenceProvider).checkOnStartup,
            onChanged: (value) async {
              try {
                await ref
                    .read(updatePreferenceProvider.notifier)
                    .setEnabled(value);
              } catch (_) {
                if (!context.mounted) return;
                displayInfoBar(
                  context,
                  builder: (context, close) => InfoBar(
                    title: const Text('更新设置保存失败，请重试'),
                    severity: InfoBarSeverity.error,
                    onClose: close,
                  ),
                );
              }
            },
          ),
        ),
        SettingRow(
          label: '不再提醒',
          control: ToggleSwitch(
            key: const ValueKey('mute-update-reminders'),
            checked: ref.watch(updatePreferenceProvider).muteReminders,
            onChanged: (value) async {
              try {
                await ref
                    .read(updatePreferenceProvider.notifier)
                    .setMuted(value);
              } catch (_) {
                if (!context.mounted) return;
                displayInfoBar(
                  context,
                  builder: (context, close) => InfoBar(
                    title: const Text('更新设置保存失败，请重试'),
                    severity: InfoBarSeverity.error,
                    onClose: close,
                  ),
                );
              }
            },
          ),
        ),
        SettingRow(
          label: state.phase == UpdatePhase.current ? '已是最新版本' : '软件更新',
          control: Button(
            key: const ValueKey('check-for-updates'),
            onPressed: state.busy || state.phase == UpdatePhase.ready
                ? null
                : () => controller.check(),
            child: Text(state.phase == UpdatePhase.checking ? '检查中…' : '检查更新'),
          ),
        ),
        if (available) ...[
          const SizedBox(height: 12),
          Text(
            'v${state.release!.version} · ${(state.release!.size / 1048576).toStringAsFixed(1)} MB',
          ),
        ],
        if (state.error != null) ...[
          const SizedBox(height: 8),
          Text(state.error!, key: const ValueKey('update-error')),
        ],
        if (state.phase == UpdatePhase.downloading) ...[
          const SizedBox(height: 12),
          ProgressBar(value: state.progress * 100),
          const SizedBox(height: 4),
          Text('下载中 ${(state.progress * 100).round()}%'),
        ],
        if (available) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (state.phase == UpdatePhase.ready ||
                  state.phase == UpdatePhase.installing)
                FilledButton(
                  key: const ValueKey('install-update'),
                  onPressed: state.busy
                      ? null
                      : () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (context) => ContentDialog(
                              title: const Text('重启并更新？'),
                              content: const Text('重启会清空本次会话的项目配置。'),
                              actions: [
                                Button(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('取消'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('重启更新'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) await controller.install();
                        },
                  child: Text(
                    state.phase == UpdatePhase.installing ? '正在重启…' : '重启并更新',
                  ),
                )
              else if (installable)
                FilledButton(
                  key: const ValueKey('download-update'),
                  onPressed: state.busy ? null : controller.download,
                  child: const Text('下载更新'),
                )
              else
                Button(
                  key: const ValueKey('manual-update-link'),
                  onPressed: () => ref
                      .read(dashboardProvider.notifier)
                      .openBrowser(state.release!.url),
                  child: const Text('前往发布页'),
                ),
              HyperlinkButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => ContentDialog(
                    title: Text('v${state.release!.version}'),
                    content: SingleChildScrollView(
                      child: SelectableText(
                        state.release!.notes.isEmpty
                            ? '此版本暂无更新说明。'
                            : state.release!.notes,
                      ),
                    ),
                    actions: [
                      Button(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('关闭'),
                      ),
                    ],
                  ),
                ),
                child: const Text('更新说明'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
