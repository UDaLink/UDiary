# Changelog

All notable changes are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- HarmonyOS and Android clients (planned).

## [0.2.0] — 2026-12-01

首个三端版本：新增 Windows 客户端，iOS / macOS 升到 0.2.0，三端共用
同一套本地库、`.udiary` 备份与 WebDAV 同步协议。

### Windows

- 新增 WinUI 3 + C# 客户端，面向 Windows 11 24H2+ x64，自包含 ZIP 分发。
- 暖纸色三栏工作台：日记本 / 标签侧栏、条目列表、衬线正文编辑器；
  窄窗口收为两栏 / 单栏，支持专注写作。
- 首次使用向导：新建加密日记库、从 `.udiary` 备份恢复、连接已有
  WebDAV 云端库；冷启动密码解锁。
- 日记本、标签、日记 CRUD；全库 FTS5 trigram 搜索；30 天回收站；
  冲突记录与本地 / 云端二选一。
- 550ms 防抖自动保存、草稿恢复、字数与保存状态；`Ctrl+N/F/R/L`
  快捷键与右键菜单。
- 加密 `.udiary` 导入 / 导出；WebDAV 测试连接、立即同步、启动与
  窗口激活自动同步。
- 设置五页：通用、同步、备份、安全、关于；数据目录定位、
  Windows Hello 开关、自动锁定。
- 核心层测试覆盖加密 envelope、JSON fixtures、CJK 搜索、回收站、
  冲突、备份 roundtrip、两个本地库通过内存 WebDAV 同步。
- GitHub Actions 增加 Windows 构建、ZIP 打包和启动冒烟测试；冒烟测试
  会确认主窗口出现，防止 XAML / PRI 资源漏打包。

### iOS

- 版本号升到 0.2.0（build 2），与 macOS / Windows 使用同一套数据格式。

### macOS

- 版本号升到 0.2.0（build 4），Universal 二进制重新构建。

### Fixed

- Windows：`dotnet publish` 默认不会把 WinUI 的 `.xbf` 与应用
  `resources.pri` 带进发布目录，导致解压后启动找不到 XAML 资源。
  发布目标现在显式包含这些文件，并用启动冒烟测试兜底。
- Windows：回收站「彻底删除」不再打开第二个 `ContentDialog`
  （同一 `XamlRoot` 同时只允许一个），改为行内二次确认。
- Windows：设置页关闭 App 锁后，Windows Hello 开关不再被错误地
  重新启用。
- Windows：状态栏同步文案、全库日记计数在启动和切换筛选时正确刷新。

### Known limitations

- Windows ZIP 未签名，首次运行可能出现 SmartScreen 提示。
- Windows 端真实 HTTP WebDAV（坚果云等）与 Windows Hello 尚未在
  多台真机上完整演练；核心同步逻辑有内存 WebDAV 集成测试。
- Windows 暂不提供 MSIX、自动更新、附件、后台同步与多窗口。
- iOS IPA 没有签名和描述文件，不能直接安装；没有 TestFlight /
  App Store 版本。
- macOS 包使用 ad-hoc 签名，没有 Developer ID，也没有经过公证。
- 冲突处理界面已实现并有核心测试，但尚未在两台真实设备同时冲突的
  场景下做完整演练。
- 暂未提供鸿蒙、Android 客户端。
- 本地数据库不加密；密码丢失后，云端与备份均无法恢复。

## [0.1.0] — 2026-12-01

首个公开版本。iOS 使用 SwiftUI，macOS 使用 SwiftUI + AppKit，两端共享
`UDiaryCore`、本地库格式与 `.udiary` 备份格式。

### iOS

- 三个入口：日记本列表、写日记、管理；打开时回到上次使用的日记本。
- 块状日记卡片：日期、所属日记本、正文摘要，按日记日期倒序。
- 全屏编辑器：正文、日记本、标签、日期、实时字数、输入草稿、450ms
  防抖自动保存与空草稿丢弃。
- 全库搜索：正文、标签名、日记本名；SQLite FTS5 trigram，短词回退到
  `LIKE`。
- 全局标签：大小写不敏感、唯一、重命名不影响历史日记。
- Argon2id + AES-256-GCM：云端文件与备份逐条加密。
- WebDAV 同步：坚果云应用密码；ETag 条件写、分片路径、请求预算、
  412 重试、429 `Retry-After` 与进度反馈。
- 冲突记录与并排处理；默认保留较新版本，旧版本不会丢失。
- 加密 `.udiary` 导出与只合并不覆盖的导入报告。
- Face ID / 设备密码 App 锁；退到后台一分钟后自动锁定。
- 日记与日记本 30 天回收站。
- 中英双语，浅色 / 深色纸墨主题。

### macOS

- 原生三栏单窗口：侧栏日记本 / 标签，紧凑条目列表，`NSTextView`
  编辑器与专注写作模式。
- 450ms 防抖自动保存、草稿恢复、字数与保存状态。
- 工具栏全库搜索（`⌘F`）；结果替换中栏，显示所属日记本与标签。
- 原生 `⌘,` 设置窗口：通用、同步、备份、安全、关于；回收站与冲突
  处理使用独立 sheet。
- 首次使用向导；从 `.udiary` 加密备份恢复（带导入报告）；连接已有
  云端库。
- 密码 + Touch ID App 锁：冷启动必须输入日记密码，派生密钥只驻留
  内存；离开或超时自动锁定。
- WebDAV 同步：启动 / 切回前台自动同步，`⌘R` 手动同步，75 秒超时，
  认证 / 限流 / HTTP 错误中文化。
- macOS 14+ Universal（Apple Silicon + Intel），独立 App 图标。

### Security

- `library_meta` 的 `passphrase_check` canary：错误密码在本地被拒绝，
  不再只派生一个未使用的密钥。设置、备份恢复和云端恢复都会写入；
  没有 canary 的旧库仍保留兼容。
- WebDAV 凭据保存在 macOS 钥匙串；日记密码从不落盘。
- 本地 SQLite 按设计为明文，依赖系统账户与 App 锁；云端与备份文件
  始终为密文。

### Fixed

- macOS：三栏 `NavigationSplitView` 中条目列表首行可能只分到偏矮的
  高度，导致选中卡片第二行摘要被底部裁切。现在为行设置能容纳“日期 +
  两行摘要”的最小高度（带标签时再留一行）。

### Known limitations

- iOS IPA 没有签名和描述文件，不能直接安装；需要自签或从源码用 Xcode
  安装，也没有 TestFlight / App Store 版本。
- macOS 包使用 ad-hoc 签名，没有 Developer ID，也没有经过公证；首次
  打开需要在 Finder 右键 →「打开」，或在系统设置中允许。
- 冲突处理界面已实现并有核心测试，但尚未在两台真实设备同时冲突的
  场景下做完整演练。
- 暂未提供鸿蒙、Android、Windows 客户端。
- 本地数据库不加密；密码丢失后，云端与备份均无法恢复。
