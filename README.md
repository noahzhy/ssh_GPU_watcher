# sshWatcher

一个极小的 macOS 状态栏 App，通过 SSH 读取远程机器的 CPU / GPU / 内存 / 温度 / 显存占用，直接显示在菜单栏里。

![App Icon](docs/app-icon.png)

## 功能

- **状态栏常驻**：圆角小面板 + 面积图，不占用 Dock（`LSUIElement`），点击展开详情卡片
- **跟随系统 SSH 配置**：自动读取 `~/.ssh/config`（含 `Include`），连接时只传别名，`User` / `Port` / `IdentityFile` / `ProxyJump` 等参数全部由配置决定
- **多卡布局**：单卡、2 卡上下分格、3 卡、4 卡田字格自动适配；多卡时左侧独立竖柱显示 CPU 占用率，单卡时 CPU 以黑色曲线叠加显示
- **实时指标**：CPU 利用率、内存占用、每张 GPU 的利用率 / 温度 / 显存，以及历史波形
- **偏好设置**：图形 / 文字两种菜单栏模式、系统色与预设/自定义强调色、开机自启
- **主机搜索**：按别名 / 地址 / 连接目标过滤 config 主机
- **设备切换即时生效**：切换主机时清空历史并以本次采样重建 GPU 列表，状态栏布局立即更新

## 截图

监控面板（点击状态栏图标展开）：

![监控面板](docs/monitor-panel.png)

设置窗口（无标题栏、圆角面板）：

![设置面板](docs/settings-panel.png)

状态栏面板样式（单卡 / 多卡 / CPU 柱），左侧为实际尺寸 40×20 pt，右侧为放大示意：

![状态栏样式](docs/menubar-styles.png)

## 安装

下载 `sshWatcher.dmg`，打开后把 `sshWatcher` 拖进 `Applications` 即可。

要求 macOS 13.0+（arm64 构建）。

## 使用

1. 启动后点击状态栏图标 → 右下角齿轮进入设置
2. 在「~/.ssh/config 中的主机」列表中选择主机并点「连接」；可用搜索框快速筛选，也可「刷新」或「编辑 config」
3. 远程机器需要 `nvidia-smi` 才会显示 GPU 指标；免密登录请配置密钥或 `ssh-agent`
4. 状态栏显示模式可在「文字 / 图形」间切换，强调色可选系统色、预设色或自定义颜色
5. 可开启「开机自启」（基于 `SMAppService`）

采集方式为调用系统 `ssh <别名>` 执行一段 shell 脚本，读取 `/proc/stat`、`/proc/meminfo` 与 `nvidia-smi`，每秒轮询一次。

## 从源码构建

```sh
./build.sh        # 编译并生成 sshWatcher.app
./build_dmg.sh    # 打包 sshWatcher.dmg（含自定义卷图标）
```

构建使用 `swiftc` 直接编译，链接 `AppKit` / `SwiftUI` / `Combine` / `ServiceManagement`，无需 Xcode 工程。仓库也提供 `Package.swift` 供 SwiftPM 使用。

## 项目结构

| 路径 | 说明 |
| --- | --- |
| `Sources/main.swift` | App 入口、状态栏渲染、GPU 面板绘制、无边框设置窗口 |
| `Sources/Views.swift` | 监控卡片、设置面板、主机列表与搜索 |
| `Sources/Models.swift` | 数据模型、SSH config 解析、持久化、主题色、登录项 |
| `Sources/SSHCollector.swift` | 轮询采集、远程脚本、解析与历史数据 |
| `AppIcon.icns` / `AppIcon.iconset` | App 与 DMG 图标资源 |
| `Info.plist` | Bundle 配置（`LSUIElement` 等） |
| `docs/` | README 配图 |
