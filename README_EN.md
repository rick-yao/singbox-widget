# SingBox Widget

[简体中文](README.md) | **English**

[![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-007AFF?logo=apple)](../../releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A lightweight macOS menu bar app to monitor and control your remote **sing-box** servers (supporting both **sing-box Native** and **Clash API**) — right from the top of your screen.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/overview.png" width="260" alt="Overview" /><br /><sub><b>Overview</b></sub></td>
    <td align="center"><img src="docs/screenshots/groups.png" width="260" alt="Nodes" /><br /><sub><b>Nodes</b></sub></td>
    <td align="center"><img src="docs/screenshots/connections.png" width="260" alt="Connections" /><br /><sub><b>Connections</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/logs.png" width="260" alt="Logs" /><br /><sub><b>Logs</b></sub></td>
    <td align="center"><img src="docs/screenshots/tools.png" width="260" alt="Network Tools" /><br /><sub><b>Network Tools</b></sub></td>
    <td align="center"><img src="docs/screenshots/tailscale.png" width="260" alt="Tailscale" /><br /><sub><b>Tailscale</b></sub></td>
  </tr>
</table>

## Features

- **Menu Bar Live Speed**: Check upload/download speed at a glance, or hide speed to keep just a clean icon.
- **Native & Clash API Support**: Works with both **sing-box Native** and **Clash API** (including `sing-box` Clash mode and compatible backends), with automatic detection by default.
- **Multiple Servers**: Add and switch between multiple remote servers in one click, with backup import/export.
- **Overview & Mode Switch**: View live traffic trends, total usage, and switch routing modes (Rule / Global / Direct).
- **Nodes & Latency Test**: Browse proxy groups, test node speeds, and switch nodes anytime.
- **Connections & Logs**: Inspect or close active connections, and search or export live logs.
- **Network Tools** *(sing-box Native)*: Built-in network quality speed test and NAT / STUN check.
- **Tailscale** *(sing-box Native)*: View your Tailscale devices, copy IPs, switch exit nodes, and run live ping checks.
- **Bilingual & Native**: Automatically follows your Mac's language (Chinese / English) and Light / Dark Mode, with optional Launch at Login.

## Download & Install

1. Download the latest `.dmg` file from [Releases](../../releases) (works on both Apple Silicon and Intel Macs).
2. Open the `.dmg` and drag **SingBox Widget** into the **Applications** folder.
3. **First launch tip**: If macOS says the app cannot be opened because it is from an unidentified developer, open **Terminal** and run this command once:
   ```bash
   xattr -cr "/Applications/SingBox Widget.app"
   ```

## Quick Start

1. Open **SingBox Widget** from Applications (it lives in your top menu bar).
2. Click the menu bar icon to open **Settings**, then click **Add**.
3. Enter your remote server address and Secret Key (connection type defaults to **Auto**, or choose **sing-box Native** / **Clash API**), click **Test Connection**, and save.

- **Left-click** the menu bar icon to open the control panel.
- **Right-click** the menu bar icon for quick actions (switch server, switch mode, test all nodes, settings, quit).

## License

[MIT License](LICENSE) · Thanks to [sing-box](https://github.com/SagerNet/sing-box).
