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
- The palette editor uses a 760-pixel column, a fixed back/title button and a vertically centered, scrollable form.
- Reduced-motion preferences disable the details and palette route transitions.

## Windows integration

The native runner retains the standard caption, system menu, drag, resize and window controls. DWM attributes 34 / 35 / 36 set border, caption and text colors; dark-mode attributes 20 / 19 provide compatibility. Explicit caption colors require Windows 11 build 22000 or later.

`assets/branding/portpilot.svg` is the icon source. Its viewBox matches the colored tile bounds. The PNG and ten-frame ICO are generated from that file; the native runner and C# launcher embed the same ICO. The optional Node tool is only used when regenerating these assets.

## Tests

Keep tests that protect the current application's behavior: scan concurrency and cleanup, firewall parsing, project state, browser URLs, palette persistence and responsive Fluent layouts. UI tests use mock services and never stop arbitrary system processes. Golden images double as README screenshots, avoiding a second image archive.

Windows font availability affects golden output. The GitHub workflow tests models, services and state and builds the Windows release; full visual tests run in a matching desktop font environment.
