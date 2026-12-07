import 'dart:convert';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

class WindowThemeSync extends StatefulWidget {
  const WindowThemeSync({
    super.key,
    required this.background,
    required this.foreground,
    required this.dark,
    required this.child,
  });
  final Color background;
  final Color foreground;
  final bool dark;
  final Widget child;

  @override
  State<WindowThemeSync> createState() => _WindowThemeSyncState();
}

class _WindowThemeSyncState extends State<WindowThemeSync> {
  static const channel = MethodChannel('port_pilot/window_theme');
  bool scheduled = false;
  (int, int, bool)? sent;

  @override
  void initState() {
    super.initState();
    synchronize();
  }

  @override
  void didUpdateWidget(covariant WindowThemeSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    synchronize();
  }

  void synchronize() {
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      scheduled = false;
      if (!mounted) return;
      final values = (
        widget.background.toARGB32(),
        widget.foreground.toARGB32(),
        widget.dark,
      );
      if (values == sent) return;
      sent = values;
      try {
        final result = await channel.invokeMapMethod<String, dynamic>('apply', {
          'background': values.$1,
          'foreground': values.$2,
          'dark': values.$3,
        });
        if (Platform.environment['PORTPILOT_WINDOW_THEME_TRACE'] == '1') {
          debugPrint(
            'PORTPILOT_WINDOW_THEME ${jsonEncode({'background': values.$1, 'foreground': values.$2, 'dark': values.$3, ...?result})}',
          );
        }
      } on MissingPluginException {
        return;
      } on PlatformException catch (error) {
        debugPrint('Window theme: ${error.code}');
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
