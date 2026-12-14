# 连接与使用 · User guide

[中文首页](../README.md) · [English](#english) · [操作演示](GALLERY.md) · [Agent CLI](CLI.md)

Windows 和 Linux 预览版请参阅[安装、主机指纹、文件操作和快捷键](DESKTOP.md)。以下说明面向 Apple 客户端。

## 第一次连接

1. 在“服务器”中添加一台 Linux 主机，填写名称、地址、SSH 端口和用户名。服务商决定可用的月流量接口，普通 SSH 功能不需要云平台凭据。
2. 检查主机密钥。在服务商控制台或向管理员取得对应算法的 SHA256 指纹，确认一致后信任。如果已保存的主机密钥发生变化，请先核实原因。
3. 在 Mac 上选择已有密钥、导入私钥、创建专用密钥或使用密码。需要把公钥写入自己管理的服务器时，可用“安装到服务器”功能。测试连接后保存。
4. 在 iPhone 或 iPad 上可直接添加服务器，或在“设置”导入服务器配置 JSON。每台设备都需要自行核对指纹并填写凭据。手机和平板可以独立连接。

Mac 使用系统 OpenSSH 和独立的 `known_hosts`。监控复用 SSH 连接。出现登录失败时请检查账号、认证方式和密钥。密码、密钥口令和云 API 凭据保存在钥匙串。Mac 应用自行创建的密钥保存在历史兼容目录 `~/Library/Application Support/BWMonitor/Keys/`，可在“设置 → 安全”复制公钥。

移动端使用 Citadel，私钥保存在设备钥匙串中。推荐使用 Ed25519 或服务器允许的密码登录。可导入 OpenSSH Ed25519、RSA 和未加密 RSA PEM。当前移动端依赖的 RSA 签名存在兼容限制，要求 RSA SHA2 的主机请改用 Ed25519。无需降低服务器的算法要求。

## 看懂监控

Mac 总览默认显示最近 24 小时。用图表右上角切换 1 小时、6 小时、24 小时、7 天或 30 天，悬停查看对应采样值。实际范围受本机历史保留天数与已有样本限制。右侧显示上下行速率和 1、5、15 分钟平均负载。小组件可以跟随当前服务器，或固定显示指定主机。

移动端的“服务器”显示最近一次采样摘要。点入“监控”后可下拉刷新，或打开每 10 秒自动刷新。移动系统可能在后台暂停采样。检查采样时间，避免把旧值当成实时读数。

网卡累计数据覆盖主机开机以来的流量。云平台月流量按对应服务商的统计周期单独查询。下面列出 Apple 客户端的读数来源。

| 服务商 | 需要的配置 | 显示口径 |
| --- | --- | --- |
| BandwagonHost / KiwiVM | VEID 和 API Key | `getServiceInfo` 提供的已用量、套餐额度和重置时间 |
| AWS Lightsail | 实例名称、区域和只读 AWS 凭据 | 按 UTC 自然月汇总 `NetworkIn` 与 `NetworkOut` |
| Vultr | 实例 ID 和只读 Token | 聚合 UTC 每日出站用量。单实例配额仅作参考，账户流量池可能不同 |
| Hetzner Cloud | 实例 ID 和只读 Token | 当月出站字节数。重置日期为日历估算 |
| DigitalOcean、阿里云、腾讯云、Oracle Cloud、通用 Linux | 仅需 SSH | 支持系统监控、文件和命令，未接入月账单 API |

Lightsail 使用 `GetInstance`、`GetBundles` 和 `GetInstanceMetricData`。可按套餐手动填写流量额度。云平台测试使用固定响应，实际账单请以服务商控制台为准。可查阅 [Vultr API](https://www.vultr.com/api/) 和 [Hetzner Cloud API](https://docs.hetzner.cloud/reference/cloud)。

## 文件与终端

Mac 文件页从 SSH 用户主目录开始。支持输入远程路径、复制路径、选择多个文件和从访达拖入上传。移动端支持系统文件选择器，下载后可以保存或分享。上传保留同名文件，需先在本地改名。当前不支持整目录上传。

| Mac 快捷键 | 操作 |
| --- | --- |
| `⌘ F` | 聚焦当前目录的名称筛选 |
| `⌘ ⇧ .` | 显示或隐藏点文件 |
| `⌘ ↑` | 前往上一级 |
| `⌘ R` | 刷新当前目录 |

Mac 使用 GNU `find` 列目录，发布上传文件需要 `ln -T` 和支持硬链接的文件系统。传输经系统 OpenSSH 的 SFTP 通道进行。iOS 直接通过 SFTP 列目录和传输。仅允许 SFTP 的账号不具备执行 Linux 采样命令所需的 SSH Shell 权限。

Mac 终端支持交互式会话。移动端“终端”每次执行一条 SSH 命令，最长 30 秒，输出上限 2 MB。需要持续交互的 `vim` 和 `top` 请在 Mac 上使用。

## 更新与语言

Mac 可在“ServerDock → 检查更新”或设置里的软件更新入口检查 GitHub Releases。自动检查默认开启。更新器会使用发布说明里的 DMG 摘要并检查应用签名。如果当前应用所在目录不可写，请通过安装包手动更新。Mac 界面支持简体中文和英文，可在系统的“语言与地区”中单独指定。

## English

For Windows and Linux, see the [desktop guide](DESKTOP.md#english). The following instructions cover Apple clients.

Add a Linux host with an SSH user and port. Compare the host key with an independent SHA256 fingerprint before accepting it. Stop if a trusted key changes unexpectedly. The Mac app can use existing keys, create a dedicated key, install its public key on an authorized server or use password authentication. Test the connection before saving.

Mac uses system OpenSSH with a separate known-hosts file. App-generated private keys remain in `~/Library/Application Support/BWMonitor/Keys/` for compatibility. Passwords, key passphrases and cloud credentials use Keychain. Configuration exports can contain hostnames and usernames. Treat them as private even though they exclude credentials.

Mobile credentials stay on each device. Configuration import does not transfer secrets. Prefer Ed25519 or password authentication where permitted. The mobile client can import unencrypted RSA PEM keys but its SSH dependency has limited RSA SHA2 compatibility. Keep your server's SSH policy intact.

Mac charts cover one hour to 30 days, subject to available samples and retention. Hover to inspect a sample. Mobile shows the last observation time and can refresh every ten seconds in the foreground. Linux interface counters cover time since boot. Provider transfers are queried separately. KiwiVM reports plan usage. Lightsail sums inbound and outbound traffic over a UTC month. Vultr aggregates outbound usage with an indicative per-instance quota. Hetzner shows outbound bytes with an estimated calendar reset. Other listed providers support SSH without a billing API.

On Mac, use Command-F to filter, Command-Shift-Period to show dotfiles, Command-Up for the parent directory and Command-R to refresh. Directory listings require GNU `find`. Uploads require `ln -T` and hard-link support. Both Apple clients transfer individual files through SFTP and preserve existing remote names. Mobile can save or share downloads. Interactive sessions are available on Mac. Mobile runs one-shot commands with a 30-second timeout and a 2 MB output limit.

Use Check for Updates on Mac for GitHub Releases. The updater reads the DMG checksum from the notes and verifies the app signature. The Mac app follows the system's per-app language setting for English or Simplified Chinese.
