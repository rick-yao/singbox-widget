# SingBox Widget

<p align="left">
  <strong>English</strong> | <a href="README_CN.md">简体中文</a>
</p>

[![Platform](https://img.shields.io/badge/platform-macOS%2014.0%2B%20(Universal)-007AFF?logo=apple)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org/)
[![Dependencies](https://img.shields.io/badge/dependencies-zero-34C759)](#zero-dependencies--performance)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A native **Swift + SwiftUI + AppKit** macOS menu bar controller for managing one or more remote `sing-box` instances over **gRPC-Web (`daemon.StartedService`)**, built with **zero third-party dependencies**.

> SingBox Widget speaks the same `daemon.StartedService` gRPC-Web protocol as [`SagerNet/sing-box-dashboard`](https://github.com/SagerNet/sing-box-dashboard), wrapped in a native macOS frosted-glass menu bar interface.

---

## Key Features

- **Native Menu Bar Presence**
  - Runs strictly as a menu bar accessory (`LSUIElement = true`, no Dock icon) showing a status icon alongside fixed-width live uplink / downlink speeds (`↑ / ↓`), with a **Hide Menu Bar Speed** toggle for icon-only mode.
  - **Left-Click Control Center Panel**: Non-activating, instant single-click macOS frosted-glass popover (`424 × 564 pt`) adapting seamlessly to Light and Dark appearance.
  - **Right-Click Context Menu**: Quickly switch remote servers, change Clash Mode, run latency tests across all outbound groups, close all active connections, reconnect, open settings, or quit.

- **6 Focused Dashboard Tabs**
  - **Overview**: Real-time uplink/downlink throughput with 30-second sparklines, cumulative traffic totals, remote memory & Goroutines, inbound/outbound counts, Clash Mode switcher, and quick actions.
  - **Groups**: Outbound groups collapsed by default for fast scanning, outbound type & delay badges, one-click outbound selection (`SelectOutbound`), and per-node / per-group / test-all URL latency checks (`URLTest`).
  - **Connections**: Live streaming connection inspector with state filtering (Active / Closed / All), keyword and field-prefix search (`network:`, `outbound:`, `inbound:`, etc.), persisted sort & filter preferences, full metadata inspection, and single/bulk connection termination.
  - **Logs**: Live streaming log viewer with WCAG-aware ANSI color rendering, search highlighting, persisted level filter / line wrap / auto-scroll options, copy, clear, and export to file.
  - **Tools**: Built-in **Network Quality** throughput & RPM benchmark (`StartNetworkQualityTest`) and **STUN / NAT** detection (`StartSTUNTest`) with a searchable outbound picker and persisted settings.
  - **Tailscale**: Real-time Tailnet status viewer for self & peer devices, quick IP / MagicDNS copy, Exit Node switching, live streaming Ping latency chart (Direct / Peer Relay / DERP), authentication URL opening, and logout.

- **Deprecated Configuration Warnings**
  - Automatically queries `GetDeprecatedWarnings` on connection and displays an unobtrusive top banner whenever the remote `sing-box` uses deprecated options, complete with version timelines, migration doc links, session dismiss, and permanent mute toggle.

- **Multi-Server Management & Bilingual UI**
  - Dedicated transparent-titlebar Settings window (`820 × 580 pt`) supporting multiple remote servers (name, URL, Secret Key, per-server self-signed TLS trust), live **Test Connection**, drag-to-reorder, dashboard-compatible JSON import/export, and `SMAppService` **Launch at Login**.
  - **Bilingual (English / Simplified Chinese)**: Automatically follows macOS system language (falling back to **English** for any non-Chinese/non-English system language), with instant live switching in **General Settings** without restarting.
  - Local server credentials are stored in `~/Library/Application Support/SingBoxWidget/servers.json` with strict `0600` (owner-only) file permissions.

- **Zero Dependencies & Performance**
  - Hand-written zero-copy Proto3 codec and `application/grpc-web+proto` / `grpc-web-text` framing in pure Swift.
  - Strict single-tab on-demand streaming: Groups, Connections, Logs, Tools, and Tailscale streams start only when viewing that tab and are cancelled & reclaimed immediately on tab switch or panel close. When **Hide Menu Bar Speed** is enabled and the popover is closed, background status streaming pauses automatically.

---

## Screenshots

> Add sanitized Light & Dark mode screenshots to `docs/screenshots/` before publishing your first release.

---

## Remote `sing-box` Prerequisites

SingBox Widget communicates with remote `sing-box` via the `daemon.StartedService` **gRPC-Web** endpoint (identical to [`SagerNet/sing-box-dashboard`](https://github.com/SagerNet/sing-box-dashboard)):

1. Ensure your remote `sing-box` instance exposes the daemon gRPC-Web interface and note its URL (e.g., `http://192.168.1.2:9090` or `https://box.example.com`) and optional `secret`.
2. On first launch, SingBox Widget opens **Settings → Servers**. Click **Add**, enter the backend URL and Secret Key (enable **Allow Self-Signed / Insecure TLS Certificates** if behind a self-signed HTTPS reverse proxy).
3. Click **Test Connection** to verify connectivity, then save.

---

## Installation

### Option 1: Download Prebuilt Universal Binary (Recommended)

1. Download `SingBox-Widget-v*-macOS-Universal.dmg` (or `.zip`) from the [Releases](../../releases) page (supports both Apple Silicon and Intel Macs running macOS 14.0+).
2. Drag **SingBox Widget.app** into `/Applications`.
3. **macOS Gatekeeper Notice**: Prebuilt GitHub Releases are ad-hoc signed (not Apple notarized). If macOS blocks the first launch, clear the quarantine flag once in Terminal and reopen the app:
   ```bash
   xattr -cr "/Applications/SingBox Widget.app"
   ```

### Option 2: Build from Source

Requirements: **macOS 14.0+**, **Xcode 16+** (Swift 6.0), and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (only needed if you edit `project.yml`).

```bash
# 1. (Optional) Regenerate the Xcode project from project.yml
xcodegen generate

# 2. Run all unit tests
xcodebuild test \
  -project SingBoxWidget.xcodeproj \
  -scheme SingBoxWidget \
  -destination 'platform=macOS'

# 3. Build a Universal Release binary (Apple Silicon + Intel)
xcodebuild build \
  -project SingBoxWidget.xcodeproj \
  -scheme SingBoxWidget \
  -configuration Release \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO
```

---

## Versioning & Releases

App version numbers are maintained from a single source of truth in [`Config/Version.xcconfig`](Config/Version.xcconfig) (`MARKETING_VERSION` & `CURRENT_PROJECT_VERSION`), with release history tracked in [`CHANGELOG.md`](CHANGELOG.md).

Use [`scripts/version.sh`](scripts/version.sh) to manage versions and trigger automated GitHub Releases:

```bash
./scripts/version.sh show          # Show current version, build number, and latest tag
./scripts/version.sh bump patch    # Increment patch version & build (e.g., 1.1 -> 1.1.1)
./scripts/version.sh bump minor    # Increment minor version & build (e.g., 1.1 -> 1.2)
./scripts/version.sh set 2.0 10    # Set explicit version & build number
./scripts/version.sh tag           # Create annotated Git tag v<version>
git push origin main --tags        # Pushing a v* tag triggers GitHub Actions Release
```

---

## Acknowledgements & License

- Protocol compatibility is based on [`SagerNet/sing-box`](https://github.com/SagerNet/sing-box) and [`SagerNet/sing-box-dashboard`](https://github.com/SagerNet/sing-box-dashboard). SingBox Widget is an independent native Swift implementation and includes no upstream source or `.proto` files.
- Released under the [MIT License](LICENSE).
