# Changelog

本项目采用语义化版本号管理，版本单一数据源位于 [`Config/Version.xcconfig`](Config/Version.xcconfig)。

## [1.1.1] - 2026-12-14

### Improved
- 优化 SwiftUI 复杂视图表达式的类型检查性能（拆解 `unifiedTitleBar`、`tabSelector`、`ConnectionRowCard`、`GeneralSettingsView` 与工具页输入框），大幅缩短本机与 CI 编译耗时。
- 改进 Xcode 16 / macOS 15 SDK 编译兼容性（为 macOS 27 专属状态栏 API 增加编译期保护、为工具页自由视图函数补齐 `@MainActor`）。
- 加速 GitHub Actions CI 与 Release 构建流程：接入 `DerivedData` 缓存，跳过 CI 无用的索引与预览动态库生成。

## [1.1] - 2026-12-14

### Added
- 完整中 / 英文双语界面支持，覆盖全部弹窗标签页、设置窗口、右键菜单、状态栏提示、系统主菜单、时间格式化与网络错误提示。
- 通用设置新增「界面语言」选择器（跟随系统 / 简体中文 / English），支持即时热切换无需重启并持久化保存；默认跟随系统语言，若系统主语言非中英文则自动回退为英文。

## [1.0] - 2026-12-14

### Added
- 原生 Swift + SwiftUI + AppKit macOS 菜单栏小组件（`LSUIElement = true`，零第三方依赖）。
- 基于 gRPC-Web (`daemon.StartedService`) 的远程 `sing-box` 多实例管理、切换、导入/导出与自签 TLS 证书信任。
- 状态栏实时上下行网速显示，支持一键开启「隐藏速度」纯图标模式与开机自动启动（`SMAppService`）。
- 6 大功能标签页：
  - **概览**：实时上下行速率、趋势图、累计流量、内存/Goroutines、连接数与 Clash Mode 切换。
  - **节点**：策略组默认收起、节点切换与单组/单节点/全部延迟测速。
  - **连接**：实时连接监控、状态筛选、前缀搜索、排序持久化、详情查看与单条/全部断开。
  - **日志**：实时日志订阅、ANSI 彩色解析、搜索高亮、级别筛选/换行/自动滚动持久化及复制导出。
  - **工具**：Network Quality 测速与 STUN/NAT 类型检测。
  - **Tailscale**：本机与对等设备监控、Exit Node 切换、实时 Ping 延迟折线图与认证管理。
- 废弃配置警告顶部提醒、详情展示与迁移文档跳转。
- 统一版本管理（`Config/Version.xcconfig`、`AppVersion` 模型、`scripts/version.sh` 版本号与 Tag 管理脚本）。
