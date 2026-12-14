# 构建与测试 · Build and test

[中文首页](../README.md) · [English](#english)

## Windows 与 Linux

[ServerDockDesktop](../ServerDockDesktop) 使用 Go、Wails、React 和 TypeScript。构建机需要 Go 1.26 或更新版本、Node.js 24 或更新版本、npm 和 Python 3.10+。Windows 可把下方的 `python3` 换为 `py -3`。

```sh
git clone https://github.com/elovria/serverdock.git
cd serverdock/ServerDockDesktop
python3 packaging/build.py --platform windows --arch amd64
python3 packaging/build.py --platform linux --arch arm64 --reuse-ui
```

直接运行 `python3 packaging/build.py` 一次生成全部 6 个包和校验表，默认输出到项目根目录的 `outputs/1.6.0-preview.1/`。它会执行 `npm ci`、前端测试与生产构建，将 UI 静态资源嵌入 GUI。Windows 使用固定版本 go-winres 生成图标和版本资源。Linux 使用 GTK 4、WebKitGTK 6.0 和 Wails 的 purego 构建。`--reuse-ui` 只适合当前端产物和源代码一致时使用。每次运行写出本次所选包的校验表。

```sh
go test -race ./internal/...
go vet ./internal/...
cd frontend
npm test
npm run build
```

Go 核心测试使用临时回环 SSH 服务器。Windows 下可用 `go test ./internal/...` 代替需要本机 C 工具链的竞态检测。应用层测试在完成前端构建后运行。Linux 使用 `CGO_ENABLED=0 go test -tags production,purego ./...`，Windows 使用 `go test -tags production ./...`。[持续集成](../.github/workflows/desktop.yml) 会在独立的 Windows 和 Linux x64 环境验证 CLI 和图形窗口。参见[安装与系统依赖](DESKTOP.md)。

## Apple 平台

使用完整 Xcode。以下命令已在 Xcode 27.2 中验证，Swift 包采用 Swift 6。若 Xcode 位于其他目录，请相应修改 `DEVELOPER_DIR`。

```sh
git clone https://github.com/elovria/serverdock.git
cd serverdock
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

### macOS

```sh
swift test
xcodebuild -project ServerDock.xcodeproj -scheme ServerDock \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath work/Mac.noindex CODE_SIGNING_ALLOWED=NO build
```

未签名编译用于检查源码。要在本机使用钥匙串、小组件和登录启动，请在 Xcode 中为 `ServerDock` 与 `ServerDockWidget` 配置自己的开发团队，使用匹配的应用标识、App Group 和签名。若修改 App Group，请同步检查两个 target 的授权文件和 [WidgetSnapshot.swift](../ServerDockCore/Shared/WidgetSnapshot.swift)。

在 Scheme 的 Run 参数中添加 `--demo` 可用样例数据查看界面。验证真实 SSH 链路时，请提供自己的隔离测试环境。未配置这些变量时，核心测试会跳过实时 SSH 套件。

```sh
BWMONITOR_TEST_SSH_HOST=127.0.0.1 BWMONITOR_TEST_SSH_PORT=2222 \
BWMONITOR_TEST_SSH_USER="$USER" BWMONITOR_TEST_SSH_KEY=/path/to/test-key swift test
```

### iOS 与 iPadOS

Xcode 会解析 [已锁定的 Swift 包版本](../ServerDockIOS.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved)。先查看本机可用的模拟器，替换下面的设备名。运行测试时保留默认模拟器签名，钥匙串测试需要有效授权。

```sh
xcrun simctl list devices available
xcodebuild test -project ServerDockIOS.xcodeproj -scheme ServerDockIOS \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath work/iOS.noindex -parallel-testing-enabled NO
```

`--demo` 启动服务器列表。加上 `--demo-monitor` 或 `--demo-files` 可直接预览对应页面。真机安装请在 Xcode 的 Signing & Capabilities 中选择自己的团队、可用的 Bundle ID 和目标设备。以下命令仅验证通用设备架构的编译。

```sh
xcodebuild -project ServerDockIOS.xcodeproj -scheme ServerDockIOS \
  -destination 'generic/platform=iOS' -configuration Release \
  -derivedDataPath work/iOS.noindex CODE_SIGNING_ALLOWED=NO build
```

### 代码导航

| 目录 | 职责 |
| --- | --- |
| [ServerDockDesktop](../ServerDockDesktop) | Windows / Linux 桌面版、Agent CLI、Go 核心和打包脚本 |
| [ServerDockApp](../ServerDockApp) | Mac 仪表盘、菜单栏、终端、文件与应用更新 |
| [ServerDockCore](../ServerDockCore) | 服务器模型、SSH、监控、历史记录、API、CLI |
| [ServerDockWidget](../ServerDockWidget) | 小组件、服务器选择和快照展示 |
| [ServerDockIOS](../ServerDockIOS) | iPhone 和 iPad 界面、移动端 SSH 与 SFTP |
| [Tests/ServerDockCoreTests](../Tests/ServerDockCoreTests) | 核心测试与可选 SSH 集成测试 |

工程、源码、模块和 Scheme 使用 ServerDock 名称。旧版 Bundle ID、数据目录、钥匙串服务、小组件标识和部分环境变量使用历史兼容值，改名时请勿批量替换。

## English

For **Windows and Linux**, enter `ServerDockDesktop` with Go 1.26+, Node 24+, npm and Python 3.10+ installed. Run `python3 packaging/build.py` to test and embed the UI, build both architectures, collect dependency notices and produce ZIP, tar.gz and deb packages plus SHA256SUMS.txt in `outputs/1.6.0-preview.1/`. Select a single target with `--platform windows --arch amd64` or `--platform linux --arch arm64`. See the [native test workflow](../.github/workflows/desktop.yml) and the [desktop guide](DESKTOP.md#english).

The commands above were verified using Xcode 27.2. Use the full Xcode developer directory. Build the `ServerDock` scheme in `ServerDock.xcodeproj` for macOS 15 or later. Run `swift test` for the core suite. Set the four optional `BWMONITOR_TEST_SSH_*` variables only for an isolated SSH fixture.

The unsigned build command checks compilation. For regular use, configure signing for the app and widget with your team, matching identifiers, entitlements and App Group. The historical identifiers retain access to existing data and must stay consistent across targets.

Use the `ServerDockIOS` scheme in `ServerDockIOS.xcodeproj` for iOS and iPadOS 18 or later. Choose an installed simulator in the test command. Keep simulator signing enabled for Keychain tests. The generic arm64 build checks compilation only. Physical devices require your own provisioning and signing in Xcode.

Launch either Apple app with `--demo` to use sample data. Mobile also accepts `--demo-monitor` and `--demo-files` together with `--demo`.
