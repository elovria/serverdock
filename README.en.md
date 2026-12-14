<p align="center">
  <img src="docs/media/icon.png" width="88" height="88" alt="">
</p>

<h1 align="center">ServerDock</h1>

<p align="center"><strong>Monitor Linux servers, run SSH commands and transfer files from Mac, Windows, Linux, iPhone and iPad.</strong></p>

<p align="center">
  <a href="https://github.com/elovria/serverdock/releases/latest"><strong>Download for Mac</strong></a> ·
  <a href="https://github.com/elovria/serverdock/releases/tag/v1.6.0-preview.1"><strong>Windows &amp; Linux preview</strong></a> ·
  <a href="https://elovria.com/apps/serverdock?lang=en">Website and downloads</a> ·
  <a href="docs/GALLERY.md">Product tour</a> ·
  <a href="docs/CLI.md#english">Agent CLI</a> ·
  <a href="docs/BUILDING.md#english">Build from source</a> ·
  <a href="README.md">简体中文</a>
</p>

<p align="center">
  <a href="docs/GALLERY.md"><img src="docs/media/mac-overview-en.png" width="100%" alt="ServerDock for Mac with CPU and memory history, network rates and monthly transfer usage"></a>
</p>

<p align="center"><sub>Native macOS window with sample data · <a href="https://github.com/elovria/serverdock/releases/download/v1.5.5/ServerDock-1.5.5-demo.mp4">22-second video</a> · <a href="docs/GALLERY.md">Watch the tour and view screenshots</a></sub></p>

## From a spike to a shell

Spot a CPU spike, narrow the chart to the last hour, then open a terminal or browse files on the same host. Every client connects directly over SSH. Basic monitoring works without a server-side agent or cloud API credentials.

| Task | Mac | Windows and Linux preview | iPhone and iPad |
| --- | --- | --- | --- |
| Check resources | Live metrics, history from one hour to 30 days, services and processes | Live data, up to 30 days of trends and read-only service and process lists | Per-host summaries, network rates and optional foreground refresh |
| Track monthly transfer | Usage, quota, reset date and forecast | Usage, traffic direction, quota and reset date | Usage, quota and reset date |
| Manage files | SFTP, Finder drag and drop, path copying and filtering | SFTP, single-file transfers, path copying and filtering | SFTP, document picker, sharing and filtering |
| Run commands | Interactive SSH, system terminal and JSON CLI | Interactive SSH and JSON CLI | One-shot SSH commands with selectable output |
| Keep an eye on hosts | Menu bar, widgets, notifications and launch at login | Manual or automatic refresh every 5–60 seconds | Direct connections without a Mac relay |

<p align="center">
  <a href="docs/media/windows-overview-en.png"><img src="docs/media/windows-overview-en.png" width="49%" alt="ServerDock on Windows 11"></a>
  <a href="docs/media/linux-network-en.png"><img src="docs/media/linux-network-en.png" width="49%" alt="Network history on Ubuntu"></a>
</p>

<p align="center"><sub>Windows 11 and Ubuntu · <a href="docs/DESKTOP.md#english">Desktop setup</a> · <a href="https://github.com/elovria/serverdock/releases/download/v1.6.0-preview.1/ServerDock-1.6.0-preview.1-linux-demo.mp4">24-second Linux video</a></sub></p>

<p align="center">
  <img src="docs/media/iphone-servers.png" width="31%" alt="Two sample servers with resource meters on iPhone">
  &nbsp;
  <img src="docs/media/iphone-monitor.png" width="31%" alt="CPU, memory, disk, swap and network on iPhone in dark mode">
  &nbsp;
  <img src="docs/media/iphone-files.png" width="31%" alt="Remote folder and filename filtering on iPhone">
</p>

<p align="center"><sub>Chinese UI in the iOS 26.5 simulator with sample data · <a href="docs/media/ipad-monitor.png">View iPad screenshot</a></sub></p>

## Get started

**Mac · macOS 15 or later on Apple silicon**

Download the DMG from [Releases](https://github.com/elovria/serverdock/releases/latest) and drag ServerDock into Applications. The ZIP contains the same app.

> [!IMPORTANT]
> Version 1.5.5 uses an Apple Development signature and has not been notarized by Apple. macOS may block it. Check the SHA-256 hashes in the release notes or [build with your own signing identity](docs/BUILDING.md#english).

To explore the dashboard with sample data, launch a separate demo instance after installing the app.

```sh
open -na /Applications/ServerDock.app --args --demo
```

**Windows and Linux · [1.6.0-preview.1](https://github.com/elovria/serverdock/releases/tag/v1.6.0-preview.1)** &nbsp; [![Windows and Linux build and test status](https://github.com/elovria/serverdock/actions/workflows/desktop.yml/badge.svg)](https://github.com/elovria/serverdock/actions/workflows/desktop.yml)

Choose x64 for Intel or AMD, or ARM64 for an Arm computer. Extract the Windows ZIP and open `ServerDock.exe`. On Linux, install the deb or extract the tar.gz archive and run `./ServerDock`. Choose **Explore demo** to try it offline.

These preview packages are unsigned. Check their SHA-256 hashes on the release page. The UI needs WebView2 on Windows or GTK 4 and WebKitGTK 6.0 on Linux. See the [installation guide](docs/DESKTOP.md#english) for Ubuntu 24.04 and its optional AppArmor profile. Mac updates remain on the stable channel.

**iPhone and iPad · iOS / iPadOS 18 or later**

Open the [iOS project](ServerDockIOS.xcodeproj) in Xcode and select your development team to install it. The release provides source for iOS and iPadOS. No IPA is distributed. Each device uses its own credentials and connects directly over SSH and SFTP.

**Connect your first server**

1. Add the hostname, SSH port and username in Servers. Choose Generic Linux for unlisted providers.
2. Compare the host fingerprint with an independent source such as the provider console before trusting it. Choose key or password authentication.
3. Test and save on desktop, or save and refresh in Monitor on mobile. Add read-only cloud credentials only if you need provider transfer data.

Monthly transfer APIs are available for KiwiVM, AWS Lightsail, Vultr and Hetzner Cloud. Interface counters and provider billing data measure different things. See the [usage guide](docs/USAGE.md#english) for details.

## Agents and automation

The Windows ZIP includes `.\bin\serverdock.exe`. In the Linux portable folder, run `./bin/serverdock`. The deb installs `serverdock` on PATH. Run `--demo status` with these CLIs to inspect sample JSON.

**Use the CLI built into the Mac app**

Move ServerDock to Applications. A terminal or agent can run the same executable directly. This command lists the available operations without opening a window or connecting to a server.

```sh
/Applications/ServerDock.app/Contents/MacOS/ServerDock --cli help --json
```

**Optional shortcut**

Run `install-cli` once to create the `serverdock` launcher. The `export` line adds the launcher directory to the current shell's PATH. An agent with a different PATH can always use the full path above.

```sh
/Applications/ServerDock.app/Contents/MacOS/ServerDock --cli install-cli
export PATH="$HOME/.local/bin:$PATH"
serverdock help --json
serverdock servers
```

Right-click a host in Servers to copy its status command with a UUID. These examples assume a configured, trusted host named `Web`.

```sh
serverdock status "Web"
serverdock files "Web" --path /var/www
serverdock exec "Web" -- uname -s
```

Data commands emit JSON with `schemaVersion: 1`. Existing `bwmonitor` launchers remain compatible. The [CLI guide](docs/CLI.md#english) covers batch results, file transfers, scripts and error handling.

[Windows and Linux release notes](https://github.com/elovria/serverdock/releases/tag/v1.6.0-preview.1) · [Mac release notes](https://github.com/elovria/serverdock/releases/tag/v1.5.5) · [Build and test](docs/BUILDING.md#english) · [Report an issue](https://github.com/elovria/serverdock/issues)

Mac upgrades preserve the identifiers used by saved servers, Keychain items and history. Please redact hosts, usernames, credentials and sensitive command output in reports.
