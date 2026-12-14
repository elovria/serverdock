<p align="center">
  <img src="docs/media/icon.png" width="88" height="88" alt="">
</p>

<h1 align="center">ServerDock</h1>

<p align="center"><strong>从 Mac、Windows、Linux、iPhone 或 iPad 监控服务器，通过 SSH 执行命令，用 SFTP 管理文件。</strong></p>

<p align="center">
  <a href="https://github.com/elovria/serverdock/releases/latest"><strong>下载 Mac 版</strong></a> ·
  <a href="https://github.com/elovria/serverdock/releases/tag/v1.6.0-preview.1"><strong>Windows / Linux 预览版</strong></a> ·
  <a href="https://elovria.com/apps/serverdock">官网与下载</a> ·
  <a href="docs/GALLERY.md">软件演示</a> ·
  <a href="docs/CLI.md">Agent 与脚本</a> ·
  <a href="docs/BUILDING.md">从源码构建</a> ·
  <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="docs/GALLERY.md"><img src="docs/media/serverdock.gif" width="100%" alt="ServerDock 操作演示，切换 1 小时和 30 天趋势，查看网络与月流量，再显示隐藏文件并筛选 site"></a>
</p>

<p align="center"><sub>Mac 版真实窗口录屏，使用内置演示数据。<a href="https://github.com/elovria/serverdock/releases/download/v1.5.5/ServerDock-1.5.5-demo.mp4">下载 22 秒 MP4</a> · <a href="docs/GALLERY.md">查看高清截图和操作时间轴</a></sub></p>

## 从总览到终端

在总览看 CPU、内存、磁盘和交换空间，切到过去一小时定位负载尖峰，再打开同一台主机的终端或文件目录。各客户端通过 SSH 直接连接 Linux 服务器。基础监控无需安装服务端程序，也无需云平台 API 凭据。

| 你想做的事 | Mac | Windows 与 Linux 预览版 | iPhone 与 iPad |
| --- | --- | --- | --- |
| 查看资源用量 | 实时指标、1 小时至 30 天的趋势图、服务与进程 | 实时指标、最长 30 天的本机趋势、只读进程和服务 | 多机用量摘要、网络速率、前台自动刷新 |
| 跟踪月度流量 | 已用量、配额、重置时间与用量预测 | 使用量、进出方向、配额和重置日期 | 已用量、配额和重置日期 |
| 处理远程文件 | SFTP、访达拖入上传、路径复制、名称筛选 | SFTP 单文件传输、隐藏项、筛选和路径复制 | SFTP、文件选择器、下载分享、名称筛选 |
| 执行命令 | 交互式 SSH 终端、系统终端、JSON CLI | 交互式 SSH 终端、JSON CLI | 一次性 SSH 命令，可复制输出 |
| 随时查看状态 | 菜单栏、小组件、通知和登录启动 | 5 至 60 秒自动刷新或手动查询 | 手机或平板直连，无需 Mac 中转 |

<p align="center">
  <a href="docs/media/windows-overview-zh.png"><img src="docs/media/windows-overview-zh.png" width="49%" alt="Windows 11 浅色总览"></a>
  <a href="docs/media/linux-overview-zh.png"><img src="docs/media/linux-overview-zh.png" width="49%" alt="Ubuntu 深色总览"></a>
</p>

<p align="center"><sub>Windows 11 和 Ubuntu 的真实窗口 · <a href="docs/DESKTOP.md">桌面版安装与动图</a> · <a href="https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-linux-demo.mp4">24 秒 Linux 演示</a></sub></p>

<p align="center">
  <img src="docs/media/iphone-servers.png" width="31%" alt="iPhone 服务器列表，同时查看两台样例主机的 CPU、内存和磁盘用量">
  &nbsp;
  <img src="docs/media/iphone-monitor.png" width="31%" alt="iPhone 深色监控页，显示资源用量、采样时间和上下行速率">
  &nbsp;
  <img src="docs/media/iphone-files.png" width="31%" alt="iPhone 文件页，通过文件名筛选远程目录">
</p>

<p align="center"><sub>iOS 26.5 模拟器中的中文界面与样例数据 · <a href="docs/media/ipad-monitor.png">查看 iPad 版</a></sub></p>

## 开始使用

**Mac · macOS 15 及以上，Apple 芯片**

从 [GitHub Releases](https://github.com/elovria/serverdock/releases/latest) 下载 DMG，把 ServerDock 拖到“应用程序”。也可以下载 ZIP 并解压。同一版本的两种安装包包含相同的应用。

> [!IMPORTANT]
> 1.5.5 使用 Apple Development 开发签名，未经 Apple 公证，macOS 可能阻止打开。可在发布页核对 SHA-256，或[用自己的签名从源码构建](docs/BUILDING.md)。

还没有服务器也可以体验。把应用放入“应用程序”后，在终端运行下面的命令即可打开独立的演示窗口。

```sh
open -na /Applications/ServerDock.app --args --demo
```

**Windows 与 Linux · [1.6.0-preview.1](https://github.com/elovria/serverdock/releases/tag/v1.6.0-preview.1)** &nbsp; [![Windows 和 Linux 的构建与测试状态](https://github.com/elovria/serverdock/actions/workflows/desktop.yml/badge.svg)](https://github.com/elovria/serverdock/actions/workflows/desktop.yml)

Intel 和 AMD 64 位电脑选 x64，ARM 电脑选 ARM64。Windows 解压 ZIP 后运行 `ServerDock.exe`。Linux 可安装 deb 或解压 tar.gz 后运行 `./ServerDock`。点击“体验演示”即可离线试用。

预览包未签名，请在发布页核对 SHA-256。Windows 界面需要 WebView2，Linux 需要 GTK 4 与 WebKitGTK 6.0。Ubuntu 24.04 用户请阅读[安装说明及可选的 AppArmor 配置](docs/DESKTOP.md#ubuntu-2404)。预览版独立发布，Mac 稳定更新通道保持在 1.5.5。

**iPhone 与 iPad · iOS / iPadOS 18 及以上**

仓库提供 [iOS 工程](ServerDockIOS.xcodeproj)，请用 Xcode 选择自己的开发团队并安装。当前发布页不提供 IPA。设备可以直接连接 SSH 和 SFTP，需在每台设备上单独配置凭据。

**连接第一台服务器**

1. 打开“服务器”，添加主机地址、端口和 SSH 用户名。未列出的服务商可选“通用 Linux”。
2. 从服务器控制台等独立来源核对主机指纹，确认匹配后再信任。选择密钥或密码登录。
3. 在桌面端测试连接并保存，或在移动端保存后打开“监控”刷新。需要账单流量时，再填对应平台的只读 API 凭据。

支持 KiwiVM、AWS Lightsail、Vultr 和 Hetzner Cloud 的月流量查询。服务器网卡计数和服务商账单采用不同口径。[查看各平台统计方式、密钥管理和文件操作](docs/USAGE.md)。

## 给 AI Agent 和脚本

桌面端的 `serverdock` 命令使用图形界面保存的配置与主机指纹。Windows 从解压目录运行 `.\bin\serverdock.exe --demo status`，Linux 便携版运行 `./bin/serverdock --demo status`。deb 安装后可直接使用 `serverdock`。

**直接使用 Mac 应用内置的 CLI**

把 ServerDock 放入“应用程序”后，终端或 Agent 可以直接调用同一个可执行文件。以下命令只读取命令清单，无需打开窗口或连接服务器。

```sh
/Applications/ServerDock.app/Contents/MacOS/ServerDock --cli help --json
```

**可选的快捷命令**

如果想直接输入 `serverdock`，运行一次 `install-cli` 即可创建启动脚本。`export` 只影响当前终端。若 Agent 的 PATH 没有包含 `~/.local/bin`，可继续使用上面的完整路径。

```sh
/Applications/ServerDock.app/Contents/MacOS/ServerDock --cli install-cli
export PATH="$HOME/.local/bin:$PATH"
serverdock help --json
serverdock servers
```

在 Mac 的服务器列表中右键主机，可以复制带 UUID 的查询命令。以下示例假设已添加并信任一台名为 `Web` 的服务器。

```sh
serverdock status "Web"
serverdock files "Web" --path /var/www
serverdock exec "Web" -- uname -s
```

数据命令返回 `schemaVersion: 1` 的 JSON。旧的 `bwmonitor` 命令仍可用。[CLI 使用手册](docs/CLI.md) 包含批量查询、文件传输、多行脚本和失败处理。

## 版本与反馈

[Windows 和 Linux 预览说明](https://github.com/elovria/serverdock/releases/tag/v1.6.0-preview.1) · [Mac 1.5.5 发布说明](https://github.com/elovria/serverdock/releases/tag/v1.5.5) · [中英文构建与测试说明](docs/BUILDING.md) · [反馈问题](https://github.com/elovria/serverdock/issues)

Mac 从旧版升级时可保留服务器配置、钥匙串和历史记录。提交问题前，请遮挡真实主机、用户名、令牌和命令输出中的敏感信息。
