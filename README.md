<p align="center">
  <img src="assets/branding/portpilot.svg" width="72" height="72" alt="PortPilot">
</p>

# PortPilot

Windows 本地开发服务管理工具。查看 Node / Python 正在监听的端口，打开网页、独立窗口预览、停止进程，以及检查局域网访问。

**Windows x64 · Flutter · Fluent UI**

[下载](https://github.com/syyyh/port-pilot/releases/latest) · [反馈问题](https://github.com/syyyh/port-pilot/issues) · [架构说明](docs/architecture.md)

## 界面

本地服务列表直接展示访问地址及常用操作。宽窗口并排显示服务详情，窄窗口切换为详情页。

![本地服务](assets/screenshots/services.png)

“启动项目”集中显示工作目录、启动命令、运行状态和常用操作，使用方法见[启动项目](#启动项目)。

![启动项目](assets/screenshots/projects.png)

| 设置与深色模式 | 配色编辑 |
| --- | --- |
| ![设置](assets/screenshots/settings.png) | ![配色编辑](assets/screenshots/palette-editor.png) |

截图使用示例数据。

## 功能

- **发现服务**：列出名称包含 Node 或 Python 的 TCP 监听进程，按地址、端口、PID、进程或启动命令搜索。
- **打开网页**：使用默认浏览器打开地址，使用 Edge / Chrome 独立窗口预览，或在新窗口中批量打开全部服务。
- **管理进程**：复制地址、查看详情，确认后停止单个或批量选中的进程；同一 PID 只停止一次。
- **启动项目**：填写工作目录、命令和端口后启动、停止或重启项目。项目配置仅保留在当前会话中。
- **局域网访问**：检查防火墙规则，创建或撤销由 PortPilot 管理的规则，并提供局域网地址。
- **外观**：深色模式、跟随系统、五色配色导入、命名保存和最近 30 组历史配色。配色编辑支持预览及删除历史记录。
- **桌面适配**：按逻辑尺寸布局，可收缩侧栏；详情和配色编辑带过渡动画，并响应系统减少动画设置。Windows 11 标题栏随主题同步。
- **应用更新**：启动时检查一次，可手动检查、下载、校验并重启更新。“不再提醒”会关闭新版通知，保留手动检查功能。

## 使用

1. 从 [Releases](https://github.com/syyyh/port-pilot/releases/latest) 下载 `PortPilot.exe`，双击运行。
2. 先启动你的 Node / Python 开发服务，PortPilot 会自动发现监听端口。
3. 点击服务地址打开网页；点击“详情”查看进程与局域网访问设置。

快捷键：`F5` 刷新，`Esc` 关闭详情或退出配色编辑。

自动刷新在扫描完成 **3 秒后**开始下一轮；单轮超时为 **20 秒**，连续失败时最多退避至 **30 秒**。自动、手动刷新共用互斥限制，应用退出时 Windows Job Object 回收扫描子进程。

### 启动项目

点击右上角“添加项目”，填写后保存。以截图中的 Python 项目为例：

| 字段 | 示例 | 作用 |
| --- | --- | --- |
| 项目名称 | `本地 API` | 显示在项目列表中 |
| 工作目录 | `C:\workspace\api` | 执行启动命令的目录，需已存在 |
| 启动命令 | `python -m http.server 8000` | 在该目录启动一个 Python HTTP 服务 |
| 端口 | `8000` | 用于生成默认访问地址，应与命令实际监听的端口一致 |
| 预览地址（可选） | `http://localhost:8000` | 留空时使用 `http://localhost:端口`，也可填写完整的 HTTP / HTTPS 地址 |

启动前需安装相应运行环境和项目依赖。Node 项目可按自身脚本填写，例如 Vite 项目使用 `npm run dev -- --port 3000`，端口填写 `3000`。端口字段用于访问地址，服务监听端口由启动命令决定。

| 操作 | 作用 |
| --- | --- |
| 启动 / 打开 | 启动命令；运行后该按钮变为“打开”，使用默认浏览器访问项目地址 |
| 重启 | 停止当前运行的项目后重新启动；已停止的项目直接启动 |
| 停止 | 确认后结束由该项目启动的进程树 |
| 独立窗口 | 使用 Edge / Chrome 的独立窗口预览运行中的项目 |
| 移除 | 确认后移除列表配置，已经启动的进程继续运行 |

**项目配置仅保留在当前会话中，关闭软件或重启更新后清空。** 如需结束开发服务，请先点击“停止”；退出 PortPilot 只自动回收端口扫描进程。

### 局域网访问

服务必须监听 `0.0.0.0`、`::` 或实际网卡地址。只监听 `127.0.0.1` / `::1` 时，放行防火墙仍不能让其他设备访问，需要调整服务的启动参数。

PortPilot 创建的规则限定为当前 TCP 端口、**Private 网络**、**LocalSubnet**，写入时由 Windows 请求管理员权限。撤销只删除由 PortPilot 为对应端口创建的规则。停止受保护进程可能需要以同等权限运行 PortPilot。

### 更新软件

在“设置 → 应用”检查版本、查看更新说明，点击“下载更新”后显示进度。下载完成并通过大小与 SHA-256 校验后，点击“重启并更新”。重启会清空本次会话的项目配置。

“启动时检查更新”和“不再提醒”分别保存；开启“不再提醒”后不会弹出新版通知，仍能手动检查。检查采用 HTTPS 请求和超时限制，不调用 PowerShell，不定时轮询。

单文件启动器会传入自身路径，隐藏的 C# 更新助手等待旧程序退出后替换外层 EXE。新版完成首帧启动后才删除备份；替换或启动失败时保留或恢复旧版。普通 Flutter 调试 / 解压目录运行版提供发布页链接进行手动更新。

2.3.0 及更早版本需要先手动下载一次带更新功能的版本。安装目录不可写时，软件会保留当前版本和已下载包，并提示错误。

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
| 更新检查及提醒偏好 | `%LOCALAPPDATA%/PortPilot/updates.json` |
| 更新包与交接记录 | `%LOCALAPPDATA%/PortPilot/updates/` |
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
  services/     扫描、进程、浏览器、防火墙与更新
  state/        应用状态与本机偏好
  widgets/      详情过渡、设置控件与原生主题同步
windows/        Windows runner 与图标资源
assets/         Logo、应用图标与 README 界面图
tools/          单文件打包、更新助手、版本校验与图标生成
```

### 检查与构建

```powershell
flutter analyze
flutter build windows --release
powershell -NoProfile -File tools/package-single-file.ps1
```

单文件输出为 `dist/PortPilot.exe`。也可运行 `build/windows/x64/runner/Release/port_pilot.exe`，但需同时携带该目录内的 DLL 与 `data`。

GitHub Actions 执行版本一致性校验、静态分析、Windows 构建和单文件打包。

### 发布更新

同时更新 `pubspec.yaml`、`lib/core/app_info.dart` 和 `tools/SingleFileLauncher.cs` 的版本，并在 `CHANGELOG.md` 增加对应版本说明。构建脚本会校验版本一致性。

```powershell
git tag v2.4.0
git push origin main v2.4.0
```

替换为本次发布的版本号。版本标签触发 Windows 构建、打包和 Release 上传，附件固定命名为 `PortPilot.exe`。客户端读取 GitHub 最新正式 Release 的版本、附件大小和 SHA-256；不会使用草稿或预发布版本。

### 重新生成图标

正常运行和构建不需要 Node.js。修改 `assets/branding/portpilot.svg` 后，可选用 Node.js 20+ 生成 PNG 和十档 ICO：

```powershell
npm install --prefix tools
npm run --prefix tools icons
```

Windows runner 与单文件启动器共用 `windows/runner/resources/app_icon.ico`。SVG 画布贴合图形边界，避免任务栏图标因透明留白而显小。

## 许可证

本项目尚未指定源码许可证。第三方依赖的许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，完整依赖许可文本由 Flutter 随构建产物打包。
