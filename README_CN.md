# SingBox Widget

<p align="left">
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

[![Platform](https://img.shields.io/badge/platform-macOS%2014.0%2B%20(Universal)-007AFF?logo=apple)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org/)
[![Dependencies](https://img.shields.io/badge/dependencies-zero-34C759)](#零第三方依赖与性能设计)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

原生 **Swift + SwiftUI + AppKit** 开发的 macOS 菜单栏控制中心，通过 **gRPC-Web (`daemon.StartedService`)** 协议连接并管理一个或多个远程 `sing-box` 实例，完整零第三方依赖。

> 本项目在协议层兼容官方 [`SagerNet/sing-box-dashboard`](https://github.com/SagerNet/sing-box-dashboard) 所使用的 `daemon.StartedService` 接口，界面完全采用原生 macOS 毛玻璃风格设计。

---

## 核心特性

- **菜单栏常驻与极简交互**
  - 纯菜单栏应用（`LSUIElement = true`，不占 Dock 栏），固定宽度展示「状态图标 + 双行等宽实时上下行网速（`↑ / ↓`）」，支持在设置中一键开启 **隐藏速度** 切换为纯图标模式。
  - **左键弹窗**：单击即响应的无抢焦点现代毛玻璃浮动面板（`424 × 564 pt`），自动跟随系统浅/深色外观。
  - **右键菜单**：一键切换远程实例、切换运行模式（Clash Mode）、全部策略组测速、关闭全部连接、重新连接、打开设置或退出。

- **6 大核心功能模块**
  - **概览**：实时上下行速率与 30 秒趋势折线图、累计流量、远程内存与 Goroutines、入/出站连接数、Clash Mode 运行模式切换与常用快捷操作。
  - **节点**：策略组默认收起、按需展开，展示节点类型与延迟状态，支持点击切换节点（`SelectOutbound`）以及单节点 / 单组 / 全部策略组测速（`URLTest`）。
  - **连接**：实时流式连接监控，支持按状态（活跃 / 已关闭 / 全部）筛选、关键词及字段前缀搜索（`network:` / `outbound:` / `inbound:` 等）、按时间 / 速率 / 总流量排序并**自动持久化选项**，支持查看完整连接详情及断开单条 / 全部连接。
  - **日志**：实时订阅远程日志流，内置 ANSI 彩色转义渲染与深浅色对比度自适应、关键词高亮搜索、日志级别筛选 / 自动换行 / 自动滚动**持久化**，以及一键复制、清空与导出。
  - **工具**：内置 **Network Quality** 网络质量测速与 **STUN / NAT** 类型检测，支持可搜索出站选择器并自动记住上次测试参数。
  - **Tailscale**：实时订阅远程 Tailscale 端点状态，查看本机与对等设备、搜索并一键复制 IP / MagicDNS、切换出口节点（Exit Node）、实时 Ping 测速与直连 / DERP 趋势图，支持打开认证链接与退出登录。

- **废弃配置警告提醒**
  - 连接后自动获取远程实例的废弃配置项（`GetDeprecatedWarnings`），存在即将移除的配置时在弹窗顶部展示提醒并支持查看详情、跳转官方迁移文档，支持单次忽略或永久关闭提醒。

- **多实例管理、双语界面与安全存储**
  - 独立透明标题栏设置窗口（`820 × 580 pt`），支持添加与快速切换多个远程 `sing-box` 实例（名称、地址、Secret Key、按实例可选信任自签 TLS 证书），提供实时「测试连接」、拖拽排序、兼容 Web 端格式的 JSON 导入 / 导出及基于 `SMAppService` 的开机自动启动。
  - **中 / 英双语支持**：默认跟随 macOS 系统语言（若系统主语言非中英文则自动回退为英文），并支持在「通用设置 → 界面语言」中随时热切换，无需重启应用。
  - 本地配置保存在 `~/Library/Application Support/SingBoxWidget/servers.json`，写入时强制设置为 `0600`（仅当前用户可读）。

- **零第三方依赖与性能设计**
  - 纯 Swift 手写 `application/grpc-web+proto` / `grpc-web-text` 帧传输与零拷贝 Proto3 编解码器。
  - 严格单页按需订阅：除菜单栏状态外，节点、连接、日志、工具、Tailscale 仅在打开对应标签时建立流，切走标签或关闭弹窗即立刻取消流并释放视图树与内存缓存；开启「隐藏速度」且关窗时连后台状态流也会自动暂停。

---

## 界面预览

> 欢迎在发布前将脱敏后的浅色 / 深色模式弹窗与设置页截图放入 `docs/screenshots/` 并在此引用。

---

## 远程 `sing-box` 服务端前置条件

SingBox Widget 通过 `daemon.StartedService` 的 **gRPC-Web** 端点与远程 `sing-box` 通信（与官方 [`sing-box-dashboard`](https://github.com/SagerNet/sing-box-dashboard) 完全一致）：

1. 确认远程 `sing-box` 已启用带有 `daemon` / gRPC-Web 管理接口的运行模式，并记录监听地址（如 `http://192.168.1.2:9090` 或 `https://box.example.com`）与 `secret`。
2. 首次启动 SingBox Widget 会自动打开设置窗口，点击 **新增**，填入后端地址与 Secret Key（若使用自签 HTTPS 证书，可为该实例单独开启「允许不安全 / 自签 TLS 证书」）。
3. 点击 **测试连接** 验证联通性后保存即可在顶部菜单栏实时查看状态。

---

## 安装与使用

### 方式一：下载预编译通用版（推荐）

1. 前往本仓库的 [Releases](../../releases) 页面下载最新版本的 `SingBox-Widget-v*-macOS-Universal.dmg`（或 `.zip`，原生支持 Apple Silicon 与 Intel 双架构，要求 macOS 14.0+）。
2. 将 **SingBox Widget.app** 拖入 `/Applications`（应用程序）目录。
3. **macOS Gatekeeper 放行说明**：由于开源自动构建版本使用本地自签名（未经 Apple 付费公证），首次打开若提示「无法验证开发者」或「已损坏」，请在终端执行一次以下命令解除隔离属性后重新打开：
   ```bash
   xattr -cr "/Applications/SingBox Widget.app"
   ```

### 方式二：从源码构建

要求：**macOS 14.0+**、**Xcode 16+**（Swift 6.0）、[XcodeGen](https://github.com/yonaskolb/XcodeGen)（仅在修改 `project.yml` 时需要）。

```bash
# 1. （可选）根据 project.yml 重新生成 Xcode 工程
xcodegen generate

# 2. 运行全部单元测试
xcodebuild test \
  -project SingBoxWidget.xcodeproj \
  -scheme SingBoxWidget \
  -destination 'platform=macOS'

# 3. 构建 Apple Silicon + Intel 通用 Release 应用
xcodebuild build \
  -project SingBoxWidget.xcodeproj \
  -scheme SingBoxWidget \
  -configuration Release \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO
```

---

## 版本管理与自动发版

项目采用单一数据源管理版本号，定义位于 [`Config/Version.xcconfig`](Config/Version.xcconfig)（由 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION` 驱动），变更记录维护在 [`CHANGELOG.md`](CHANGELOG.md)。

日常发布可使用内置脚本 [`scripts/version.sh`](scripts/version.sh)，推送 `v*` Tag 后 GitHub Actions 会自动构建通用版 `.dmg` / `.zip` 与 `SHA256SUMS.txt` 并发布 Release：

```bash
./scripts/version.sh show          # 查看当前版本、Build 号与最新 Tag
./scripts/version.sh bump patch    # 递增修订号并自动 Build +1（如 1.1 -> 1.1.1）
./scripts/version.sh bump minor    # 递增次版本号并自动 Build +1（如 1.1 -> 1.2）
./scripts/version.sh set 2.0 10    # 手动指定版本号与 Build 号
./scripts/version.sh tag           # 为当前版本创建附注 Git Tag（v<version>）
git push origin main --tags        # 推送 Tag 自动触发 GitHub Actions Release
```

---

## 致谢与开源协议

- 协议接口规范参考自 [`SagerNet/sing-box`](https://github.com/SagerNet/sing-box) 与 [`SagerNet/sing-box-dashboard`](https://github.com/SagerNet/sing-box-dashboard)；本项目为完全独立的原生 Swift 客户端实现，未包含上游源码或 `.proto` 文件。
- 本项目基于 [MIT License](LICENSE) 开源。
