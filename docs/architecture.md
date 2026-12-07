# Architecture

## Application flow

`main.dart` loads appearance and palette preferences, then starts `FluentPortPilot`. `FluentDashboard` reads Riverpod state and sends actions to `DashboardController`. The previous Material interface, Compose front end and HTTP bridge are not part of this source tree.

| Area | Responsibility |
| --- | --- |
| `state/dashboard_controller.dart` | Refresh scheduling, service selection, search, project lifecycle and firewall actions |
| `services/port_scanner.dart` | PowerShell execution, single-flight scanning, timeout, cancellation and output draining |
| `services/process_controller.dart` | Starting projects and terminating requested processes |
| `services/browser_launcher.dart` | System browser, Edge / Chrome app windows and open-all |
| `services/firewall_manager.dart` | Private-network LocalSubnet rules owned by PortPilot |
| `state/appearance_controller.dart` | Theme preference |
| `state/palette_controller.dart` | Five-color parsing, derived themes, serialized persistence and history |
| `widgets/service_details_transition.dart` | Interruptible details entry / exit |
| `widgets/window_theme_sync.dart` | Coalesced native theme updates over a method channel |
| `services/update_service.dart` | HTTPS release metadata, streaming download, byte-count / SHA-256 checks and helper handoff |
| `state/update_controller.dart` | Single-flight checks, one startup check, download / install states and independent reminder preferences |
| `tools/UpdateHelper.cs` | Preflight validation, graceful process shutdown, atomic outer-EXE replacement and startup rollback |

## Scan lifecycle

The controller waits three seconds after a completed scan before scheduling another. Manual and automatic refresh share one in-flight scan. Timeout kills the owned PowerShell process, waits for exit and drains streams before releasing it. Failure increases the delay up to 30 seconds; success resets it.

The Windows runner assigns scan processes to a Job Object with `KILL_ON_JOB_CLOSE`. Closing the app normally or terminating it closes the job handles, allowing Windows to end those scan processes. These jobs do not own development servers or browser windows.

## Layout

- Pages use a centered workspace capped at 1440 logical pixels, with 24-pixel page gutters.
- Navigation starts expanded at 1150 logical pixels. User collapse survives page, theme and window changes in the session. Compact navigation retains the Fluent component's toggle behavior.
- Overview metrics and cards share 7:4 columns on wide content; below 1120 logical pixels the cards stack.
- Details share the service list at content widths of at least 900 logical pixels; narrower widths show a dedicated details view.
- Service links and wrapped actions share a left edge. Project names, commands and actions share a 32-pixel inset after the folder icon. Action groups use eight-pixel gaps.
- Settings use single-layer cards, 16-pixel gutters and one to four columns. Card width is capped at 360 logical pixels.
- Setting labels, switches and update actions share a 36-pixel minimum row height and a common right edge through `SettingRow`; taller text can expand the row.
- The palette editor uses a 760-pixel column, a fixed back/title button and a vertically centered, scrollable form.
- Reduced-motion preferences disable the details and palette route transitions.

## Windows integration

The native runner retains the standard caption, system menu, drag, resize and window controls. DWM attributes 34 / 35 / 36 set border, caption and text colors; dark-mode attributes 20 / 19 provide compatibility. Explicit caption colors require Windows 11 build 22000 or later.

`assets/branding/portpilot.svg` is the icon source. Its viewBox matches the colored tile bounds. The PNG and ten-frame ICO are generated from that file; the native runner and C# launcher embed the same ICO. The optional Node tool is only used when regenerating these assets.

## Single-file updates

The launcher sets `PORTPILOT_LAUNCHER_PATH`, `PORTPILOT_LAUNCHER_PID` and `PORTPILOT_UPDATE_HELPER` for the Flutter child. The updater replaces that outer launcher, never the unpacked Flutter executable. It copies the helper outside the extraction directory before handing over, so the original launcher's cleanup cannot remove a running helper.

The Dart layer permits only HTTPS GitHub release and asset hosts, rejects non-stable releases and invalid asset metadata, bounds manifest / package sizes, streams bytes to a partial file and verifies the digest before renaming. Checks are triggered once at startup or manually; no updater PowerShell process or periodic timer is used.

The helper independently verifies the candidate hash, file version and original process paths. It prepares the candidate in the target directory before asking the old app to close, waits for both the Flutter app and launcher to exit, then uses Windows file replacement with a backup. New startup writes an atomic readiness marker after the first frame. The helper retains the backup until that marker arrives, or restores the old program if startup fails. A per-target mutex prevents concurrent helper installs. Network / check failures do not replace the running app.

Startup checks and muted reminders are independent preferences stored together with serialized atomic writes. Muting suppresses version notifications while retaining manual operations. Session-only project configuration is explicitly mentioned in the restart confirmation.

## Verification

Before a release, verify scan concurrency and cleanup, project state, palette persistence, responsive Fluent layouts and the update replacement / rollback flow. Process checks must use owned instances rather than arbitrary system processes.

The public source tree contains the application, build tools and three README screenshots. Local validation fixtures and image baselines are maintained outside the repository. GitHub Actions checks version consistency, runs static analysis, builds Windows and packages the single-file release.
