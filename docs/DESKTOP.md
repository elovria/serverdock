# ServerDock for Windows & Linux

[中文首页](../README.md) · [English](#english) · [1.6.0-preview.1](https://github.com/elovria/serverdock/releases/tag/v1.6.0-preview.1) · [操作录像](https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-linux-demo.mp4) · [源码](../ServerDockDesktop)

通过 SSH 直接连接 Linux 服务器。桌面窗口和 Agent 命令行共用本机的配置、主机指纹和系统凭据库。没有服务器时，点“体验演示”查看两台样例主机。

[![Ubuntu 中的 ServerDock 离线演示，切换资源趋势、网络、流量、文件和服务器](media/serverdock-linux.gif)](https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-linux-demo.mp4)

## 下载与架构

| 系统 | Intel / AMD 64 位 · x64 | ARM64 |
| --- | --- | --- |
| Windows | [ZIP](https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-windows-x64.zip) | [ZIP](https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-windows-arm64.zip) |
| Ubuntu / Debian | [deb](https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-linux-x64.deb) | [deb](https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-linux-arm64.deb) |
| Linux 便携版 | [tar.gz](https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-linux-x64.tar.gz) | [tar.gz](https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-linux-arm64.tar.gz) |

> [!IMPORTANT]
> 这是单独发布的桌面预览版，安装包未签名。请从仓库发布页下载并对照 [SHA256SUMS.txt](https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/SHA256SUMS.txt)。Windows 可能提示发布者未知。Mac 用户请使用 [1.5.5 稳定版](https://github.com/elovria/serverdock/releases/tag/v1.5.5)。

## Windows

在“设置 → 系统 → 系统信息”查看系统类型。普通 Intel 和 AMD 电脑选 x64，ARM 电脑选 ARM64。完整解压 ZIP，打开 `ServerDock.exe`。界面需要 Microsoft Edge WebView2 Runtime。下面的 PowerShell 示例在解压后的 `ServerDock` 目录运行。

```powershell
.\ServerDock.exe --demo
.\bin\serverdock.exe version
.\bin\serverdock.exe help --json
.\bin\serverdock.exe --demo status
```

CLI 放在 `bin` 子目录。需要直接输入 `serverdock` 时，可以把该目录加入用户 PATH。密码、口令和云平台密钥默认保存在 Windows 凭据管理器。

## Linux

运行 `uname -m`。`x86_64` 选 x64，`aarch64` 选 ARM64。界面依赖 GTK 4 和 WebKitGTK 6.0，默认使用桌面 Secret Service 保管凭据。仅使用 CLI 时无需打开图形窗口。以下以 x64 为例，ARM64 用户把文件名里的 `x64` 换成 `arm64`。

**Ubuntu 与 Debian 系列**

```sh
sudo apt install ./ServerDock-1.6.0-preview.1-linux-x64.deb
/usr/lib/serverdock/ServerDock --demo
serverdock --demo status
```

安装后也能从应用菜单启动。普通运行无需管理员权限。

**便携版**

```sh
tar -xzf ServerDock-1.6.0-preview.1-linux-x64.tar.gz
cd ServerDock
./ServerDock --demo
./bin/serverdock help --json
./bin/serverdock --demo traffic
```

### Ubuntu 24.04

若窗口未出现，终端提示 `bwrap: setting up uid map: Permission denied`，请先检查系统日志。Ubuntu 24.04 的[用户命名空间限制](https://documentation.ubuntu.com/release-notes/24.04/#unprivileged-user-namespace-restrictions)可能影响 WebKitGTK 沙箱启动。遇到该问题时请使用 deb 安装版。包内含一份[可选 AppArmor 配置](../ServerDockDesktop/packaging/ubuntu-24.04.apparmor)，仅匹配由管理员安装的 `/usr/lib/serverdock/ServerDock`，不会自动加载。

管理员审阅后可在当前启动周期加载，再用普通用户打开应用。请勿将配置指向用户可写目录。

```sh
sudo apparmor_parser -r /usr/share/doc/serverdock/ubuntu-24.04.apparmor
/usr/lib/serverdock/ServerDock --demo
```

## 连接与操作

1. 点“添加服务器”，填写名称、地址、SSH 端口、用户名和登录方式。可选择本机私钥或密码。
2. 先获取主机指纹，与服务商控制台等独立来源核对。确认后点“测试 SSH 并保存”。指纹变更会阻止连接。
3. 总览显示 CPU、内存、根分区和交换空间。网络页提供接口速率与累计流量。鼠标悬停或用方向键定位原始采样值。自动刷新失败会暂停，并保留上次成功采样的时间。
4. 月流量是可选项。选择支持的服务商，在“月度流量”里补充实例与只读 API 凭据。Lightsail 汇总入站和出站，Vultr 与 Hetzner Cloud 取出站，BandwagonHost 使用 KiwiVM 计数。
5. “文件”支持目录浏览、名称筛选、复制路径、单文件上传和下载。上传依赖 SFTP 的 `hardlink@openssh.com`，目的文件系统也需支持硬链接。已有同名文件会保留。终端在切换同一主机的页面时保持连接，换主机前请结束正在运行的任务。

| 快捷键 | 操作 |
| --- | --- |
| `Ctrl+N` / `Ctrl+,` | 添加主机 / 打开设置 |
| `Ctrl+R` | 刷新当前列表或指标 |
| `Ctrl+F` | 筛选文件、服务或进程 |
| `Ctrl+Shift+.` / `Alt+↑` | 切换隐藏文件 / 返回上级目录 |

主机配置位于 Windows 的 `%APPDATA%\ServerDock` 或 Linux 的 `$XDG_CONFIG_HOME/ServerDock`（通常为 `~/.config/ServerDock`）。配置包含地址、用户名、指纹和私钥路径。私钥保留在原文件中。仅会话凭据在应用退出后失效，单独启动的 CLI 无法使用。采样历史按分钟写入本机，展示最近 30 天。不同设备的主机和凭据各自管理。

预览版提供中英文、浅色与深色主题，支持查看进程和 systemd 服务。暂未提供 Apple 平台的小组件、系统通知和应用内更新。升级请下载新包替换程序，保留本机配置。详见 [Agent CLI](CLI.md)、[构建说明](BUILDING.md) 和 [各平台截图](GALLERY.md)。

## English

Choose x64 for an Intel or AMD computer, or ARM64 for Windows on Arm and Linux `aarch64`. The [preview release](https://github.com/elovria/serverdock/releases/tag/v1.6.0-preview.1) offers unsigned ZIP, tar.gz and deb packages. Check your file against the SHA-256 manifest on that page. This channel is separate from the Mac stable release.

- **Windows** — Extract the entire ZIP. Open `ServerDock.exe` with Microsoft Edge WebView2 Runtime installed. Run `.\bin\serverdock.exe --demo status` from the extracted folder. Credentials use Windows Credential Manager.
- **Linux** — The GUI requires GTK 4 and WebKitGTK 6.0. Install the deb with `sudo apt install ./ServerDock-1.6.0-preview.1-linux-x64.deb` for x64 or unpack the portable archive and run `./ServerDock`. Launch the CLI as `serverdock` after installing the deb, or `./bin/serverdock` in the portable folder. Desktop secrets use Secret Service.
- **Ubuntu 24.04** — If WebKit reports a denied `bwrap` uid map, install the deb and read the [Ubuntu 24.04 section](#ubuntu-2404). The included optional AppArmor profile applies only to the root-owned GUI path. An administrator can review it and load it for the current boot using the command above. Do not target a user-writable path.
- **First connection** — Enter a Linux SSH endpoint, username and password or local private key. Compare the SHA-256 host fingerprint with a trusted source, then test and save. A changed key blocks login. Session-only secrets expire on exit and cannot be reused by a separate CLI process.
- **Monitoring** — Review CPU, RAM, root disk, swap, network rates and local history for the last 30 days. Process and systemd service lists are read-only. Monthly usage is optional. Lightsail counts both directions, Vultr and Hetzner Cloud count outbound data, and BandwagonHost uses the provider counter.
- **Files and terminal** — Filter with `Ctrl+F`, reveal dotfiles with `Ctrl+Shift+.` and go up with `Alt+Up`. Uploads require `hardlink@openssh.com`. Single-file transfers preserve existing names and require hard-link support at the destination. Interactive SSH stays connected across pages on one host.
- **Preview scope** — Use `--demo` for an isolated, read-only tour. Saved profiles are local to each device. There are no widgets, desktop notifications or in-app updater in this preview. See the [agent CLI](CLI.md#english) and [build guide](BUILDING.md#english) for more details.
