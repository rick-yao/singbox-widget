# SingBox Widget

原生 Swift + SwiftUI 开发的 macOS 菜单栏小插件，对接官方 [`SagerNet/sing-box-dashboard`](https://github.com/SagerNet/sing-box-dashboard) 的 **gRPC-Web (`daemon.StartedService`)** 协议，支持同时管理与快速切换多个远程 `sing-box` 实例。

## 核心特性

- **菜单栏常驻**：无 Dock 图标（`LSUIElement = true`），顶部菜单栏固定宽度展示「状态图标 + 双行等宽实时上下行网速（`↑ / ↓`）」，并可在设置中开启「隐藏速度」切换为纯图标模式。
- **左键弹窗 / 右键快捷菜单**：
  - 左键点击在图标下方弹出紧凑毛玻璃 Popover（`364 × 500 pt`），自动跟随系统浅/深色外观。
  - 右键点击直接唤起原生快捷菜单：切换远程实例、切换运行模式（Clash Mode）、全部测速、关闭全部连接、打开设置、退出。
- **核心功能（4 标签）**：
  - **概览**：实时上下行速率与 30 秒趋势折线图、累计流量、内存与 Goroutines、入/出站连接数、Clash Mode 模式切换、快捷操作。
  - **节点**：展示策略组与节点类型（默认收起，点击展开）、点击切换节点（`SelectOutbound`）、单组/单节点/全部延迟测速（`URLTest`）。
  - **连接**：实时流式连接监控，支持按状态（活跃 / 已关闭 / 全部）筛选、关键词及字段前缀搜索（`network:` / `outbound:` / `inbound:` 等）、按时间/速率/总流量排序、查看连接详情（规则、代理链、进程、流量）以及断开单条/全部连接。
  - **Tailscale**：实时订阅远程 Tailscale 端点状态、查看本机与对等设备、搜索与一键复制 IP/MagicDNS、切换出口节点（Exit Node）、实时 Ping 测速与直连/DERP 状态折线图、支持打开认证链接与退出登录。
- **多端兼容与分层保活**：
  - 支持配置多个远程实例（名称、URL、Secret Key、按实例可选信任自签 TLS 证书），独立设置窗口提供实时「测试连接」、拖拽排序、JSON 导入/导出及基于 `SMAppService` 的开机自启。
  - 后台仅保活轻量状态与流量流，策略组与连接列表在弹窗打开对应页面时按需订阅、关窗即释放，并支持休眠唤醒与网络恢复自动重连。
- **零第三方依赖**：纯 Swift 实现 `application/grpc-web+proto` 帧传输与 Proto3 编解码，配置保存于 `~/Library/Application Support/SingBoxWidget/servers.json`（权限 `0600`）。

## 构建与测试

要求：macOS 14.0+、Xcode 16+、[XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```bash
# 重新生成 Xcode 工程
xcodegen generate

# 编译并运行单元测试
xcodebuild test -project SingBoxWidget.xcodeproj -scheme SingBoxWidget -destination 'platform=macOS'

# 构建 Release 应用
xcodebuild build -project SingBoxWidget.xcodeproj -scheme SingBoxWidget -configuration Release
```
