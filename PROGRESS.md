# ServerDock 项目进度

## 2026-12-15 · 官网演示与内置命令行

- 对齐官网、两种语言的 README 及 CLI 指南，区分直接运行应用与可选的命令快捷入口。官网为 [ServerDock](https://elovria.com/apps/serverdock)。本轮只更新说明和项目链接，不改客户端、安装包或标签。
- 已用本机 1.5.5 (21) 直接执行应用内的 `--cli version` 和 `--cli help --json`。后者和既有 `serverdock help --json` 逐字节一致，均列出 11 条命令。开始时工作分支与 main 均为 `8e5c987`。
- 两份 README 和 CLI 指南已通过 GitHub Markdown 预览，分别渲染 4、4 和 6 个代码块，检查 54 个相对链接及锚点。配置并回读 GitHub 仓库主页为 `https://elovria.com/apps/serverdock`。工作分支与 main 沿用同一组提交进行快进同步，提交号及远程回读结果见项目共享进度表。

## 2026-12-14 · Windows 和 Linux 桌面版

- 用户追加 Windows 与 Linux 版本。目标是在同一仓库交付可启动桌面包、真实 SSH / SFTP、监控与 Agent 命令行，继续完成 Apple 端 1.5.5 的演示与 GitHub 发布。
- 验证环境为 Windows 11 ARM64 与 Ubuntu 26.04 ARM64 虚拟机，两台最初均关机。使用隔离数据、临时目录和回环测试服务，分别记录实际运行、架构与安装限制。
- 新版在 `ServerDockDesktop/` 开发，使用 Go、Wails 和嵌入式前端。已交叉编译 Linux / Windows ARM64 图形验证程序。Ubuntu 隔离 Xvfb 会话内已实测本机窗口、WebKit 与 Go 双向调用。Linux 临时工具仅在独立测试目录解包。预览版单独发布，Mac 继续使用稳定通道。
- Windows / Linux 共用 Go 核心已完成主机指纹确认、凭据系统存储与仅会话选项、交互式 SSH、Linux 指标、SFTP 文件传输及四家流量接口。Mac 的 Go 竞态检测连续两轮通过，Ubuntu ARM64 上 11 项测试通过，包括真实 /proc、临时 SSH / SFTP、改指纹拒连、二进制往返、同名保留和中途取消清理。四家云 API 使用固定响应，未接入真实账号。接续开发 CLI、图形界面及打包。
- 核心作为单独提交先推送工作分支，Windows 与 Linux 的预览成品验证后再同步至 main。
- 跨平台 CLI 与演示数据已实现。帮助 JSON 和命令参数沿用 Mac 的约定，补充离线 `--demo`，文件与执行操作默认拒绝覆盖或未信任主机。Mac 上 Go 竞态检查、vet 以及 Ubuntu ARM64 上 3 项 CLI 测试通过，已交叉编译 Windows ARM64 测试程序，待 Windows 实机环境回归。
- 桌面 CLI 提交 `e5689a8` 已推送工作分支。新界面完成中英文、深浅主题、5 档趋势、月流量、SSH 终端、文件、只读进程及服务、服务器配置与独立演示。趋势数据按分钟存储，保留 30 天。后台复用已验证的连接，切换主机会撤销旧选择器和会话。
- Windows 11 ARM64 与 Ubuntu 26.04 ARM64 均已打开原生窗口。Windows 测试服务的本地盘符转换已修复。Windows ARM64 上运行了 12 项核心测试、3 项 CLI 和 4 项桌面测试，跳过 Linux /proc 与需要额外权限的符号链接子项。Linux 实测了真实 OpenSSH、公钥指纹核验、私钥选择、首次保存后 CLI 复用、交互式终端、换页保留连接、上传与下载往返。ARM64 及 QEMU 下 x64 的 CLI 均通过 19 次真实本机 SSH / SFTP 检查。
- 修复了 GTK 环境下新增服务器对话框高度塌陷、窄窗侧栏无法展开、自动刷新反复读凭据等问题。新增连接复用测试，Go 竞态检测连续两轮、两平台交叉 vet、前端干净安装构建和 3 项 Node 测试通过。演示数据使用保留 IP，系统测试使用临时回环主机和临时密钥，真实测试机资料未加入仓库。接续制作四种架构包、部署说明及预览发布。
- `ffd3fa2` 桌面窗口已推送工作分支。已生成 Windows x64 与 ARM64 ZIP、Linux x64 与 ARM64 tar.gz 和 deb。Windows 11 ARM64 上已验证两个架构的候选包，覆盖 GUI、CLI 和版本资源，其中 x64 使用兼容层。Ubuntu 上对比两套 deb 与 tar.gz 的主程序和 CLI，相同架构下均逐字节一致。桌面菜单校验和 apt 模拟安装通过，无需向系统实际安装。
- 加入只读权限的 GitHub Actions 桌面构建与测试，覆盖 Windows 及 Ubuntu 的 x64 运行环境。接续在工作分支回读 CI 结果、检查全新构建的包与文档，再发布独立预览。
- 桌面版提交 `2b8d35d` 已推送。GitHub x64 Windows 构建、测试、CLI 和实际启动通过。Ubuntu 24.04 x64 构建与测试通过，GUI 启动时 WebKitGTK 的 bwrap 报 uid map 权限错误。按 Ubuntu 发行说明附带安装版可选 AppArmor 配置，只匹配 `/usr/lib/serverdock/ServerDock`，由管理员按需启用。保留系统策略和 WebKit 沙箱。Ubuntu 26.04 ARM64 上仅检查配置语法，未加载策略。接续在 GitHub 的临时 Ubuntu 24.04 运行器上验证。
- `d0bf394` 已推送。第二轮 Windows x64 通过。Linux 在中断上传测试发现竞态，SFTP 文件已经创建，句柄确认包尚未到达时关连接可能留下临时文件。修复后先停源文件读取，给已经发出的创建请求 750 毫秒完成关闭，超时则重新验证主机并只尝试删除本次随机临时名。新增 40 和 900 毫秒延迟回包测试，覆盖正常收尾与超时断连。
- Ubuntu ARM64 连续 300 次中途取消、6 轮延迟回包、15 项核心测试全部通过，Windows ARM64 14 项核心测试通过，跳过原生 Linux 采样和系统未授权的符号链接子项。Mac Go 竞态检测及 vet 通过。将更新工作分支并重跑 GitHub 两个 x64 环境。
- [GitHub Actions 49304239309](https://github.com/elovria/serverdock/actions/runs/49304239309) 已在 `d1da660` 全部通过。Windows x64 与 Ubuntu 24.04 x64 均完成构建、测试、打包、CLI 和桌面启动检查。临时 Ubuntu 运行器通过 dpkg 安装 deb 后为软件单独加载可选 AppArmor 配置，WebKit 首屏渲染正常。没有更改用户电脑的策略。
- 用 `git archive` 导出 `d1da660` 的全新源码，重新构建六个包。Windows ARM64 系统实测两个架构 ZIP 的界面与 CLI，Ubuntu 复核两组 deb 和 tar.gz、桌面菜单和 apt 模拟安装。两个 Linux 架构的 CLI 分别通过 19 次回环 SSH / SFTP 验证。中英文首页、说明、20 个媒体文件和 125 个相对链接已检查。新录像来自 Ubuntu 的离线窗口，1190 × 800、23.64 秒。预览文件与校验表在 `outputs/1.6.0-preview.1/`。本次更新快进到两个分支，后续公开独立预览并回读下载。
- [主分支验证](https://github.com/elovria/serverdock/actions/runs/49305390289)和[发布标签验证](https://github.com/elovria/serverdock/actions/runs/49306247099)也均通过。两封旧邮件分别对应 Ubuntu 的 WebKit 启动权限与取消上传时的文件清理，修复后工作分支、main 和发布标签连续三次通过两平台检查。中英文首页已链接实时构建状态。
- [Windows 和 Linux 预览版](https://github.com/elovria/serverdock/releases/tag/v1.6.0-preview.1)已发布到 `f817645`。与 `d1da660` 相比只更新说明与演示。已从不带登录凭据的公开链接下载 6 个程序包、MP4、校验表和首页动图，与本地逐字节比对通过。两个架构均提供 ZIP、deb 和 tar.gz。预览包未签名，也没有自动升级。Linux 需 GTK 4 和 WebKitGTK 6.0，Windows 需 WebView2。真实云账单尚未验证。
- 通过新旧三个公开 API 地址复核，Mac 稳定更新仍指向 `v1.5.5`。本机在备份和回读校验后已同步改名后的正式版。签名要求及授权保持不变，已验证新旧 CLI 帮助、版本、服务器元数据和主机信任记录。后台重开后每台主机均持续收到新数据，Spotlight 和小组件仅登记安装版。隔离 SSH 服务、测试密钥、两台虚拟机中的临时文件和重复构建副本已清理。
- 代码及发布说明已推送到 main 与 optimize/monitoring-refresh。本次将构建状态和验收记录同步到两个分支，两个发布标签保留在对应的已验证提交。

## 2026-12-14 · GitHub 项目主页与演示

- 目标：把原有 GitHub 仓库改名为 serverdock，完善项目简介、主题、默认分支说明、软件演示和应用更新入口。源码保留内部兼容标识。
- 基线：默认分支 main 仍是 e846e2f，优化分支是 dea65fe。GitHub 最近公开版本为 1.5.0。现有本地未提交的旧版改动需要单独核验。用户确认按原方式发布 1.5.5，下载页注明 Apple Development 签名且未经公证。
- 原仓库已更名为 [elovria/serverdock](https://github.com/elovria/serverdock)，补充简介和主题，同步本地 origin。仓库 ID、Star 和旧版 Releases 保留。用旧账号和旧仓库名访问主页、最新版本 API 均能跳转并返回成功。
- 1.5.5 的本机运行版本包含此前本地验证的 1.5.4 监控、钥匙串和小组件修复。本次发布将这些修复与测试一起纳入版本库，保留旧版内部标识，主应用和扩展统一为 1.5.5（21）。
- 改名前已通过 macOS 签名 Release 构建、临时回环 SSH 在内的 26 项 XCTest 与 110 项 Swift Testing，并增加新地址、双安装包摘要解析回归测试。iOS 26.5 模拟器在禁用签名时两项 Keychain 测试失败，恢复默认模拟器签名后 4 项通过。
- 用户补充要求统一工程文件名。下一步更名 Mac Xcode 工程、目录、Scheme、Swift 模块、资源及测试，同步 iOS 引用，回归旧命令与更新兼容性，重新构建后再发布。
- 工程已统一为 `ServerDock.xcodeproj`、`ServerDockApp`、`ServerDockCore`、`ServerDockWidget` 和 `Tests/ServerDockCoreTests`。Swift Package、Scheme、资源、iOS 引用及构建产物同步更新。Mac 保留原 Bundle ID、App Group、历史数据库、钥匙串服务、旧小组件 kind 与旧启动命令的相对链接。命令安装器只更新匹配本应用生成格式的脚本。
- 更名后签名 Release 构建、主程序与扩展的深度验证、两种可执行路径的版本和帮助比对、含回环 SSH 的 26 项 XCTest 与 111 项 Swift Testing、4 项 iPhone 模拟器测试均通过。`49847e5` 已推送工作分支。本组以快进方式同步 main，后续继续处理演示、文档与发布包。
- `e0aa35c` 已推送 main 和工作分支，GitHub 根目录已回读。iOS / iPadOS 源码同步到 1.5.5（21），列表增加采样概览，监控页优先显示资源、网络和采样时间。文件页加入名称筛选和空状态，上传绑定打开选择器时的连接与目录。演示模式使用保留域名，不写入真实配置。
- iOS 26.5 下检查 iPhone 17 Pro、iPhone SE 第三代与 iPad Pro 11 英寸的演示窗口，覆盖亮暗模式及大字号。6 个模拟器测试通过，其中 2 个覆盖文件筛选和上传目标，4 个覆盖 SSH、密钥导入与 SFTP。通用 iOS 设备 arm64 Release 无签名编译通过。本轮没有真机安装和 IPA 分发。
- Mac 1.5.5 的 DMG、ZIP、演示录像和校验表在 `outputs/1.5.5/`。已挂载 DMG 并解压 ZIP，确认两份应用一致、主程序与扩展签名有效。已下载 GitHub 的 1.5.0 ZIP 并核验摘要，在隔离副本上用该标签的更新器安装 1.5.5，升级后新旧入口均返回 1.5.5（21），内容与解压版一致。待完成中英文文档和 GitHub 正式发布。
- 移动端提交 `7777542` 已同步两个分支。导出干净源码重做 Debug 首次及增量构建、137 项含回环 SSH 的核心测试通过。中英文首页、操作手册、CLI、构建指南与画廊已编写。GitHub Markdown 接口对两个首页分别返回 5 张图片、3 个代码块和 1 张功能表。已检查 74 个相对链接、12 个媒体文件。演示录制只使用隔离样例窗口，MP4 时长约 22 秒。
- 发布流程先将本提交同步至 main 和工作分支，再上传 1.5.5 草稿。核对资产与旧版更新器解析后公开。Windows / Linux 另行提供预览，不改变 Mac 的稳定更新渠道。
- [v1.5.5](https://github.com/elovria/serverdock/releases/tag/v1.5.5) 已正式发布，标签、main 与工作分支在发布时均指向 `7bc3b5a`。DMG、ZIP、MP4 和 SHA256SUMS.txt 四个 GitHub 摘要均与本机一致。旧版检查器通过原更新地址下载并校验 DMG，另外三个附件用公开地址下载并逐字节比对通过。公开首页已回读文档、图片和签名提示。Apple Development 非公证签名限制已写入首页及下载页。

## 2026-12-14 · macOS 与 Agent 操作体验

- 目标：检查 Mac 日常操作和 Agent 通过 serverdock CLI 操作的实际体验，修复可复现的问题并验证兼容性。
- 基线：当前分支 `optimize/monitoring-refresh`，HEAD `e846e2f`，已安装版本 1.5.4（20）。已有未提交的监控、钥匙串、小组件和测试改动，详见 DEVELOPMENT_STATUS.md，保留原状并单独核对本轮差异。
- 已修复 exec 缺少服务器时的非法切片、参数报错混入纯文本、子命令帮助被识别为服务器、非零状态输出丢失。新增 `help --json`、`exec SERVER --stdin` 和流量能力标记。单文件下载免遍历目录，上传失败等待清理临时文件。
- 已通过签名 Release 构建。首轮临时本机 SSH 测试通过 26 个 XCTest 和 104 个 Swift Testing 测试；隔离 CLI 完成 18 项检查，包括命令双流、退出码、二进制下载和上传失败清理。未对线上主机或云 API 作写入。Mac 自带 find 和 ln 缺少 Linux 专用参数，未据此判定 Linux 列目录、上传成功。
- Mac 总览、性能、网络、服务器选择器及文件页已更新。首屏可查看四项用量、CPU/内存趋势、网络和平均负载，右键主机可复制带 UUID 的查询命令。图表按时间分段保留首尾和峰谷，悬停查询原始记录，流量预测使用有效首尾计数。
- 文件页支持 ⌘F、⌘⇧.、⌘↑、⌘R 和复制路径。传输绑定已加载的主机和目录，切换时使旧操作失效。终端视图挂载前的消息保留，服务和进程命令错误不再被管道掩盖，进程名保留空格。
- 本地签名 1.5.5（21）构建通过。含临时回环 SSH 的 26 项 XCTest、108 项 Swift Testing 和 18 个 CLI 检查通过。隔离原生窗口检查中英文、亮暗模式、窄窗口、长主机名、5 档时间范围，⌘⇧. 与 ⌘F 实测从 6 项切到 7 项，筛出 1 项。终端未挂载时的失败提示和进程名解析断言通过。演示截图仅含样例数据。
- 已单独导出本轮 Git 树验证，不含历史未提交改动。Mac Debug 工程构建通过，12 项 XCTest 与 91 项 Swift Testing 通过。此组不含工作区原有的新增测试，未指定回环 SSH 环境。
- 本机安装使用当前工作区（含之前保留的监控、小组件、钥匙串修复）和 Xcode Release 构建参数 `MARKETING_VERSION=1.5.5 CURRENT_PROJECT_VERSION=21`。未改写先前的工程版本差异。主应用和扩展的授权、签名要求与 1.5.4 一致。旧版压缩包位于 `work/agent-ux/backup.noindex/ServerDock-1.5.4-build20.zip`，已解压、目录比对、签名及 SHA-256 核验。
- 在无活动窗口和子进程时正常退出旧版，原子交换到 /Applications/ServerDock.app，后台重开。serverdock 与 bwmonitor 入口均为 build 21，帮助 JSON 和缺参处理正常，重开前后服务器元数据与主机信任状态一致。两台服务器均收到新监控样本。已注销隔离测试副本，Spotlight 仅见安装版，PlugInKit 仅登记安装版小组件。
- 限制：未在生产服务器上测试文件写入、真实 Linux 目录操作、云服务计费或 iOS。保留原有 Keychain 兼容 API 的编译弃用提示。主要界面截图位于 `outputs/mac-1.5.5/`，验证日志位于 `work/agent-ux/`。
- Git：`de8ae0d`（Agent CLI）和 `c83250c`（Mac 界面与交互）已推送到 origin/optimize/monitoring-refresh。远程自动转向 elovria/BWMonitor，保持既有 origin 设置。历史改动逐项核对后留在工作区，未合入本轮提交。未合并 main 或发布 GitHub Release。
