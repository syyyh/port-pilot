<p align="center">
  <img src="assets/branding/portpilot.svg" width="72" height="72" alt="PortPilot">
</p>

# PortPilot

Windows 本地开发服务管理工具。查看 Node / Python 正在监听的端口，打开网页、独立窗口预览、停止进程，以及检查局域网访问。

**Windows x64 · Flutter · Fluent UI**

[下载](https://github.com/syyyh/port-pilot/releases/latest) · [反馈问题](https://github.com/syyyh/port-pilot/issues) · [架构说明](docs/architecture.md)

## 界面

本地服务列表直接展示访问地址及常用操作。宽窗口并排显示服务详情，窄窗口切换为详情页。

![本地服务](test/widgets/goldens/fluent_services_1280.png)

| 设置与深色模式 | 配色编辑 |
| --- | --- |
| ![设置](test/widgets/goldens/fluent_settings_dark.png) | ![配色编辑](test/widgets/goldens/fluent_palette_import.png) |

截图使用测试数据；图片同时用于界面回归检查。

## 功能

- **发现服务**：列出名称包含 Node 或 Python 的 TCP 监听进程，按地址、端口、PID、进程或启动命令搜索。
- **打开网页**：使用默认浏览器打开地址，使用 Edge / Chrome 独立窗口预览，或在新窗口中批量打开全部服务。
- **管理进程**：复制地址、查看详情，确认后停止单个或批量选中的进程；同一 PID 只停止一次。
- **启动项目**：填写工作目录、命令和端口后启动、停止或重启项目。项目配置仅保留在当前会话中。
- **局域网访问**：检查防火墙规则，创建或撤销由 PortPilot 管理的规则，并提供局域网地址。
- **外观**：深色模式、跟随系统、五色配色导入、命名保存和最近 30 组历史配色。配色编辑支持预览及删除历史记录。
- **桌面适配**：按逻辑尺寸布局，可收缩侧栏；详情和配色编辑带过渡动画，并响应系统减少动画设置。Windows 11 标题栏随主题同步。

## 使用

1. 从 [Releases](https://github.com/syyyh/port-pilot/releases/latest) 下载 `PortPilot.exe`，双击运行。
2. 先启动你的 Node / Python 开发服务，PortPilot 会自动发现监听端口。
3. 点击服务地址打开网页；点击“详情”查看进程与局域网访问设置。

快捷键：`F5` 刷新，`Esc` 关闭详情或退出配色编辑。

自动刷新在扫描完成 **3 秒后**开始下一轮；单轮超时为 **20 秒**，连续失败时最多退避至 **30 秒**。自动、手动刷新共用互斥限制，应用退出时 Windows Job Object 回收扫描子进程。

### 局域网访问

服务必须监听 `0.0.0.0`、`::` 或实际网卡地址。只监听 `127.0.0.1` / `::1` 时，放行防火墙仍不能让其他设备访问，需要调整服务的启动参数。

PortPilot 创建的规则限定为当前 TCP 端口、**Private 网络**、**LocalSubnet**，写入时由 Windows 请求管理员权限。撤销只删除由 PortPilot 为对应端口创建的规则。停止受保护进程可能需要以同等权限运行 PortPilot。

### 配色与数据

在“设置 → 配色 → 导入配色”粘贴五个用途的六位 HEX 色值：

```text
底色：#DFECD5
标题：#3A5F4B
正文：#474B4C
按钮：#207F4C
点缀：#BA2F7B
```

支持包含颜色名称的格式，例如 `底色：艾背绿 #DFECD5`。点击“应用”才保存；返回和取消保留当前已应用主题。

| 数据 | 位置与生命周期 |
| --- | --- |
| 深浅模式偏好 | `%LOCALAPPDATA%/PortPilot/appearance.json` |
| 当前配色与历史 | `%LOCALAPPDATA%/PortPilot/palette.txt`，JSON 格式 |
| 项目配置 | 仅内存，退出后清空 |
| 单文件解压内容 | `%TEMP%/PortPilot-*`，启动器退出时尝试自动清理 |

## 开发

需要 Windows x64、Flutter **3.44.6** / Dart **3.12.2**，以及启用“使用 C++ 的桌面开发”的 Visual Studio 2022。防火墙、端口扫描和原生窗口功能依赖 Windows。

```powershell
git clone https://github.com/syyyh/port-pilot.git
cd port-pilot
flutter pub get
flutter run -d windows
```

### 技术栈

| 层 | 实现 |
| --- | --- |
| 界面 | Flutter / Dart、fluent_ui 4.16.1 |
| 状态与依赖 | Riverpod |
| 端口与防火墙 | Windows PowerShell、TCP / CIM / NetSecurity |
| 原生窗口 | C++ / Win32 / DWM、Windows Job Object |
| 单文件启动器 | C# / .NET Framework |

当前发布只有一个 Flutter 前端，服务层直接由 Riverpod 调用。

```text
lib/
  core/         版本与项目链接
  models/       服务与启动项目模型
  pages/        Fluent 界面
  services/     扫描、进程、浏览器、防火墙
  state/        应用状态与本机偏好
  widgets/      详情过渡与原生主题同步
windows/        Windows runner 与图标资源
assets/         Logo 的 SVG 源文件与应用 PNG
test/           模型、核心行为及界面回归测试
tools/          单文件打包与图标生成
```

### 检查与构建

```powershell
flutter analyze
flutter test
flutter build windows --release
powershell -NoProfile -File tools/package-single-file.ps1
```

单文件输出为 `dist/PortPilot.exe`。也可运行 `build/windows/x64/runner/Release/port_pilot.exe`，但需同时携带该目录内的 DLL 与 `data`。

UI 基准图在 Windows 上使用 Microsoft YaHei UI 等系统字体生成；不同字体或 Flutter 版本可能产生像素差异。修改界面后先检查渲染结果，再更新基准图：

```powershell
flutter test --update-goldens test/widgets/fluent_dashboard_test.dart
```

GitHub Actions 执行静态分析、模型 / 服务 / 状态测试和 Windows 构建。界面像素对比在字体一致的 Windows 开发环境中运行。

### 重新生成图标

正常运行和构建不需要 Node.js。修改 `assets/branding/portpilot.svg` 后，可选用 Node.js 20+ 生成 PNG 和十档 ICO：

```powershell
npm install --prefix tools
npm run --prefix tools icons
```

Windows runner 与单文件启动器共用 `windows/runner/resources/app_icon.ico`。SVG 画布贴合图形边界，避免任务栏图标因透明留白而显小。

## 许可证

本项目尚未指定源码许可证。第三方依赖的许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，完整依赖许可文本由 Flutter 随构建产物打包。
