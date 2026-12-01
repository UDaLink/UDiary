# 予记 · UDiary

> 写给自己的，留在自己手里。

UDiary 是一个本地优先、端到端加密的开源日记应用。没有账号系统，没有
运营服务器；日记保存在设备本地，需要跨设备时同步到你自己的 WebDAV
（坚果云已验证），上传前逐条加密。

**当前版本：0.2.0。** iOS 使用 SwiftUI；macOS 使用 SwiftUI + AppKit
（原生 `NSTextView`）；Windows 使用 WinUI 3 + C#。三端共享同一套
`.udiary` 本地库格式、加密协议与 WebDAV 同步协议。

## 下载

版本 **0.2.0**：iOS build 2，macOS build 4，Windows x64。

| 平台 | 安装包 | 说明 |
| --- | --- | --- |
| Windows 11 24H2+ x64 | [ZIP](https://github.com/UDaLink/UDiary/releases/download/v0.2.0/UDiary-0.2.0-windows-x64.zip) | 免安装、自包含；解压后运行 `UDiary.App.exe` |
| macOS 14+ | [DMG](https://github.com/UDaLink/UDiary/releases/download/v0.2.0/UDiary-0.2.0-macOS-unsigned.dmg) · [ZIP](https://github.com/UDaLink/UDiary/releases/download/v0.2.0/UDiary-0.2.0-macOS-unsigned.zip) | Universal（Apple Silicon + Intel）；ad-hoc 签名，未公证 |
| iOS / iPadOS 17+ | [IPA](https://github.com/UDaLink/UDiary/releases/download/v0.2.0/UDiary-0.2.0-iOS-unsigned.ipa) | 未签名；不能直接安装，需要自签或从源码安装 |

校验值见 Release 页的 `SHA256SUMS.txt`。

### 安装说明

**Windows**：把 ZIP 解压到一个可写目录，双击 `UDiary.App.exe`。不需要
预装 .NET 或 Windows App SDK，也不需要管理员权限。数据保存在
`%LOCALAPPDATA%\UDiary`，升级时替换程序目录即可；这不是真正的便携模式，
换电脑请用加密备份或 WebDAV 同步迁移。当前可执行文件没有代码签名，
首次运行可能出现 SmartScreen 提示，选择「更多信息 → 仍要运行」。

**macOS**：打开 DMG，把「予记」拖进「应用程序」。首次启动若被 Gatekeeper
拦住，在 Finder 中右键 App →「打开」；或到「系统设置 → 隐私与安全性」
点击「仍要打开」。当前包没有 Developer ID，也没有经过 Apple 公证。

**iOS**：IPA 没有签名和描述文件，不能双击安装，也没有 TestFlight / App
Store 版本。可以用 AltStore、Sideloadly 等工具自签，或用 Xcode 打开
`apps/apple` 工程、选择自己的开发团队后安装到设备。自签应用的有效期
由你的 Apple ID 和工具决定。

## 界面

| 日记本 | 写日记 |
| --- | --- |
| ![日记本](docs/screenshots/notebooks.png) | ![编辑器](docs/screenshots/editor.png) |

| 搜索 | 管理 |
| --- | --- |
| ![搜索](docs/screenshots/search.png) | ![管理](docs/screenshots/management.png) |

## 特性

### 三端共通

- **本地优先**：日记先写入本地 SQLite，不依赖任何厂商账号或运营服务器。
- **全库搜索**：SQLite FTS5（trigram），覆盖正文、标签、日记本名。
- **标签**：全局唯一、大小写不敏感，改名不影响历史日记。
- **本地加密备份**：导出 `.udiary`（ZIP + 单层加密载荷），导入只合并不覆盖。
- **WebDAV 同步**：坚果云应用密码；启动、切回前台、手动触发；
  ETag 条件写、分段上传、冲突保留双版本。
- **回收站**：删除的日记与日记本保留 30 天，可恢复或彻底删除。
- **中英双语**。

### iOS

- **三个入口**：日记本列表、写日记、管理。打开即落在上次使用的日记本。
- **块状日记卡片**：日期、所属日记本、正文摘要，按时间倒序。
- **输入即保存**：每次按键写入草稿，停顿 450ms 合并落库；切后台、锁屏、
  崩溃都不丢字。
- **App 锁**：Face ID / 设备密码，只锁界面，后台同步不中断。
- **纸墨视觉**，浅色 / 深色。

### macOS

- **三栏单窗口**：日记本 / 标签 / 筛选，紧凑条目列表，原生编辑器。
- **原生编辑体验**：`NSTextView` 封装，保留中文输入法、撤销 / 重做、
  查找、拼写检查和大文本性能；450ms 防抖自动保存。
- **工具栏全库搜索**：`⌘F` 聚焦，结果替换中栏，并显示所属日记本与标签。
- **专注写作**：隐藏侧栏与列表，只留正文。
- **原生设置窗口**：`⌘,` 打开，通用 / 同步 / 备份 / 安全 / 关于五页。
- **App 锁**：冷启动必须输入日记密码；运行期可用 Touch ID 快速解锁；
  离开或超时无操作自动锁定。派生密钥只驻留内存。
- **macOS 14+，Universal**（Apple Silicon 与 Intel）。

### Windows

- **WinUI 3 三栏工作台**：侧栏日记本 / 标签，中栏条目列表，右侧编辑器；
  暖纸色、衬线正文，窄窗口自动收为两栏 / 单栏。
- **原生 Windows 体验**：系统标题栏、顶部命令栏、`Ctrl` 快捷键
  （`Ctrl+N` 新建、`Ctrl+F` 搜索、`Ctrl+R` 同步、`Ctrl+L` 锁定）、
  右键菜单与文件选择器。
- **输入即保存**：550ms 防抖自动保存，切换条目前强制落盘；显示字数与
  保存状态。
- **全库搜索、标签、回收站、冲突处理**：与 Apple 端同一套数据模型。
- **加密备份与 WebDAV 同步**：导入 / 导出 `.udiary`，连接同一个
  `UDiary/v1` 云端库，与 iOS / macOS 互操作。
- **App 锁**：冷启动输入日记密码；运行期可用 Windows Hello
  （人脸 / 指纹 / PIN）快速解锁，不可用时回退密码。
- **Windows 11 24H2+，x64，自包含 ZIP**；不需要预装 .NET 或 Windows
  App SDK。

## 安全模型（摘要）

| 项目 | 选择 |
| --- | --- |
| 内容加密 | AES-256-GCM，逐文件独立 nonce |
| 密钥派生 | Argon2id（m=64 MiB, t=3, p=1, salt 16B） |
| 密钥保存 | iOS：Keychain（`AfterFirstUnlockThisDeviceOnly`）；macOS / Windows：仅内存，冷启动重输 |
| 云端可见 | schema 版本、随机 library ID、密文长度、修改时间 |
| 云端不可见 | 日记本名、标签、日期、正文、附件 |
| 密码丢失 | 云端与备份均不可恢复（设计如此） |
| 本地数据库 | SQLite 明文，依赖系统账户与 App 锁；云端与备份文件始终为密文 |

完整威胁模型见 [docs/threat-model.md](docs/threat-model.md)，加密格式见
[spec/crypto.md](spec/crypto.md)。

## 仓库结构

```
apps/
  apple/                 iOS + macOS，共享本地 SPM 包 UDiaryCore
    UDiary/              iOS App 与界面
    Mac/                 macOS App 与界面（SwiftUI + AppKit）
    MacResources/        macOS 图标与资产
    MacSupport/          macOS Info.plist
    Resources/           两端共享的中英文本地化
    Packages/UDiaryCore/ Domain / Storage / Crypto / Sync / Backup
    UDiaryUITests/       iOS 端到端冒烟测试
  windows/               Windows 客户端
    src/UDiary.Core/     领域模型、SQLite、加密、备份、同步
    src/UDiary.App/      WinUI 3 应用与界面
    tests/               核心层测试
spec/                    跨端协议：文件格式、同步、加密、版本
fixtures/                跨端测试向量
docs/                    架构、威胁模型、ADR
design/                  品牌与视觉规范
scripts/                 开发脚本
```

## 构建 iOS 版

要求：macOS + Xcode 26 及以上、iOS 17 SDK、[XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```bash
brew install xcodegen
cd apps/apple
xcodegen generate
open UDiary.xcodeproj
```

或用命令行构建与测试：

```bash
xcodebuild -project UDiary.xcodeproj -scheme UDiary \
  -destination 'platform=iOS Simulator,name=iPhone 17' build

xcodebuild test -project UDiary.xcodeproj -scheme UDiary \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

核心包可以单独测试，不依赖 Xcode 工程：

```bash
cd apps/apple/Packages/UDiaryCore
swift test
```

> 仓库不提交 `UDiary.xcodeproj`：它由 `project.yml` 生成，避免合并冲突。
> 首次 clone 后先跑一次 `xcodegen generate`。

## 构建 macOS 版

要求：macOS 14 Sonoma 及以上、Xcode 26 及以上、[XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```bash
cd apps/apple
xcodegen generate
xcodebuild -project UDiary.xcodeproj -scheme UDiaryMac \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath .build-mac build CODE_SIGNING_ALLOWED=NO
```

打 Universal 的 Release 包（Apple Silicon + Intel）：

```bash
xcodebuild -project UDiary.xcodeproj -scheme UDiaryMac \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath .build-mac-release \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO build

codesign --force --deep --sign - \
  .build-mac-release/Build/Products/Release/UDiary.app
```

当前分发包使用 ad-hoc 签名，没有 Developer ID，也没有经过公证。首次打开
若被 Gatekeeper 拦住，请在 Finder 中右键 App →「打开」，或到
「系统设置 → 隐私与安全性」允许。`dist/` 下会保留 `.app`、`.dmg` 与 `.zip`；
它们不提交到 Git。

## 构建 Windows 版

要求：Windows 11 24H2 x64、.NET 8 SDK、Visual Studio 2022 Build Tools
（含 Windows App SDK / WinUI 3 工具链）。在仓库根目录执行：

```powershell
dotnet test apps/windows/tests/UDiary.Core.Tests/UDiary.Core.Tests.csproj
dotnet build apps/windows/src/UDiary.App/UDiary.App.csproj -c Release -p:Platform=x64
```

打包自包含 ZIP：

```powershell
dotnet publish apps/windows/src/UDiary.App/UDiary.App.csproj `
  -c Release -r win-x64 --self-contained true `
  -p:Platform=x64 `
  -p:WindowsAppSDKSelfContained=true `
  -p:WindowsPackageType=None `
  -o artifacts/win-x64
```

`apps/windows` 下的核心测试与 App 构建也会在 GitHub Actions 的
`windows-latest` 上运行；CI 会启动打包后的程序并确认主窗口出现，避免
XAML 资源未进入发布目录这类只在运行时暴露的问题。

## 同步怎么配

1. 坚果云网页版 → 账户信息 → 安全选项 → 添加应用，生成应用密码。
2. iOS：App → 管理 → WebDAV 同步；macOS：予记 → 设置 → 同步；
   Windows：右上角「更多」→ 设置 → 同步。
   服务器 `https://dav.jianguoyun.com/dav/`，
   账号填邮箱，密码填**应用密码**（不是登录密码），目录保持 `UDiary/v1`。
3. 先「测试连接」，再「立即同步」。

远端只会有 `manifest.json`、`meta/*.enc` 和 `entries/<uuid前两位>/<uuid>.enc`。

## 参与

- [CONTRIBUTING.md](CONTRIBUTING.md)
- [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)
- [SECURITY.md](SECURITY.md)
- [CHANGELOG.md](CHANGELOG.md)

## 许可证

代码以 [MIT](LICENSE) 发布。名称与图标保留商标权利，见
[TRADEMARK.md](TRADEMARK.md)。第三方组件见
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

---

## English

UDiary is a local-first, end-to-end encrypted diary app. No account, no
vendor server. Entries live in a local SQLite database and sync to your own
WebDAV storage (Jianguoyun tested) as per-file AES-256-GCM ciphertext.

**Status: 0.2.0 is available for iOS, macOS, and Windows.** The Apple clients
share the `UDiaryCore` Swift package. The macOS client is a native
three-column SwiftUI + AppKit app: `NSTextView` editor, toolbar full-library
search (`⌘F`), a separate Settings window (`⌘,`), Touch ID unlock during a
session, and a password prompt on cold launch. It requires macOS 14+ and ships
as a Universal binary.

The Windows client is a WinUI 3 + C# app for Windows 11 24H2+ x64. It ships
as a self-contained portable ZIP: extract it and run `UDiary.App.exe`; no .NET
or Windows App SDK installation is required. It has the same three-column
workbench, notebook / tag / trash / conflict handling, encrypted `.udiary`
backup, and WebDAV sync as the Apple clients, plus Windows Hello unlock when
the device supports it. Data lives in `%LOCALAPPDATA%\UDiary`; this is not a
true portable mode, so use an encrypted backup or WebDAV to move machines.

Download the macOS DMG/ZIP, the unsigned iOS IPA, and the Windows ZIP from the
[latest release](https://github.com/UDaLink/UDiary/releases/latest). The macOS
build is ad-hoc signed and not notarized: right-click → Open on first launch if
Gatekeeper blocks it. The Windows executable is unsigned, so SmartScreen may
warn on first run. The IPA contains no signature or provisioning profile and
cannot be installed as-is; re-sign it with AltStore, Sideloadly, or your own
Xcode development team.

The repo is protocol-first: `spec/` defines the wire format and sync
algorithm, `fixtures/` holds cross-platform test vectors, and each platform
implements them natively.

Build iOS: `cd apps/apple && xcodegen generate && open UDiary.xcodeproj`.
Build macOS: use the `UDiaryMac` scheme; see the Chinese section above for
the exact Release / Universal commands.
Build Windows: `dotnet build apps/windows/src/UDiary.App/UDiary.App.csproj -c Release -p:Platform=x64`.
Core tests: `cd apps/apple/Packages/UDiaryCore && swift test` or
`dotnet test apps/windows/tests/UDiary.Core.Tests/UDiary.Core.Tests.csproj`.

MIT licensed. Name and icon are trademarks of the project.
