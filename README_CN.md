# SingBox Widget

[English](README.md) | **简体中文**

[![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-007AFF?logo=apple)](../../releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

一款轻量简洁的 macOS 顶部菜单栏工具，让你随时查看和控制远程 **sing-box** 服务。

## 功能一览

- **菜单栏实时网速**：在屏幕顶部随时查看上下行网速，也可以开启「隐藏速度」只保留简洁图标。
- **多服务器管理**：支持添加和一键切换多个远程 `sing-box` 实例，支持配置导入与导出备份。
- **状态概览与模式切换**：查看实时网速曲线、累计流量，一键切换规则 / 全局 / 直连模式。
- **节点测速与切换**：按策略组查看节点延迟，支持单个或全部测速并一键切换节点。
- **连接与实时日志**：查看或断开当前网络连接，支持搜索、复制与导出实时日志。
- **网络诊断工具**：内置网络质量测速与 STUN / NAT 类型检测。
- **Tailscale 管理**：查看网络设备、一键复制 IP、切换出口节点与实时 Ping 测延迟。
- **原生体验**：自动跟随系统浅色 / 深色外观，支持中英文自动跟随系统或手动切换，支持开机自启。

## 下载与安装

1. 前往 [Releases](../../releases) 下载最新的 `.dmg` 安装包（同时支持 Apple Silicon 与 Intel 芯片 Mac）。
2. 双击打开 `.dmg`，将 **SingBox Widget** 拖入 **应用程序（Applications）** 文件夹。
3. **首次打开提示**：由于开源免费应用未经苹果开发者公证，首次打开若系统提示「无法验证开发者」或「已损坏」，打开**终端**执行一次以下命令后即可正常打开：
   ```bash
   xattr -cr "/Applications/SingBox Widget.app"
   ```

## 快速上手

1. 启动 **SingBox Widget**（应用图标会出现在屏幕顶部菜单栏，不占 Dock 栏）。
2. 点击顶部图标打开设置，点击 **新增**。
3. 填入远程 `sing-box` 地址与 Secret Key，点击 **测试连接** 确认无误后保存即可使用。

- **左键点击**菜单栏图标：打开控制面板。
- **右键点击**菜单栏图标：快速切换服务器、切换运行模式、全部测速、打开设置或退出。

## 开源协议

[MIT License](LICENSE) · 致谢 [sing-box](https://github.com/SagerNet/sing-box)。
