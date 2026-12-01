# Changelog

All notable changes are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- HarmonyOS, Android, and Windows clients (planned).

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
