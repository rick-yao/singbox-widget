# Changelog

本项目采用语义化版本号管理，版本单一数据源位于 [`Config/Version.xcconfig`](Config/Version.xcconfig)。

## [1.3.1] - 2026-12-15

### Fixed
- 菜单栏图标改为预光栅化 Retina 位图渲染（`NSBitmapImageRep`），并监听系统浅色/深色外观与屏幕缩放变化，改善 `⌘ + 拖动` 排序时的图标显示稳定性。
- 修复 GitHub Actions `ci.yml` 条件表达式 YAML 语法问题，发版提交自动跳过重复 CI 运行。

## [1.3] - 2026-12-15

### Added
- **连接「按规则」子标签页**：在连接页新增第 4 个子标签 **按规则（By Rule）**，支持将当前活跃连接按路由规则聚合为可展开卡片（默认收起，点击展开查看命中该规则的连接详情与断开控制）。
- **双模式规则聚合**：
  - **Clash API 模式**：通过 `GET /rules` 自动拉取完整配置规则列表（过滤 `sniff` / `hijack-dns` 等非路由动作规则），有活跃命中的规则优先展示并支持按时间/速率/总流量排序，0 命中配置规则紧随其后。
  - **sing-box 原生模式**：按活跃连接当前命中的 `rule` 自动聚合展示，并保留规则名与连接域名/出站关键词联动搜索及筛选状态持久化。

## [1.2] - 2026-12-14

### Added
- **Clash API 双协议支持**：新增纯原生 Swift REST + WebSocket Clash API 客户端，支持与 `sing-box` 原生 gRPC-Web 实例并存管理。
- **自动协议识别**：实例配置新增「自动识别 / sing-box 原生 / Clash API」协议模式（默认自动识别），自动过滤 SPA HTML 回退响应，并在连接 Clash API 实例时自动隐藏不支持的「工具」与「Tailscale」标签页。

### Improved
- **热点性能优化**：零分配纯整数 UTF-8 ISO8601 解析器（兼容 Go 纳秒时间戳）、`/connections` 已知连接快速解码与空闲更新抑制、弹窗关闭时精简后台流、连接页去重轮询与自动协议探测结果缓存。
- **中英文 Tab 布局适配**：简体中文保持 `424pt` 紧凑宽度，英文自动适配 `464pt` 并采用按文字长度比例分配的 `ProportionalTabBarLayout`，彻底消除英文标签省略号截断。
- 修复 Clash `/version` 返回 `"sing-box v1.14.9"` 时标题栏重复显示 `vv` 前缀的问题。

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
