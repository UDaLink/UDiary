import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UDiaryStorage

struct MacSettingsView: View {
    @Bindable var model: MacAppModel

    var body: some View {
        TabView {
            MacGeneralSettingsView(model: model)
                .tabItem { Label(mLocalized("settings.general", "通用"), systemImage: "gearshape") }
                .accessibilityIdentifier("settings.general")

            MacSyncSettingsView(model: model, settings: model.settings)
                .tabItem { Label(mLocalized("settings.sync", "同步"), systemImage: "arrow.triangle.2.circlepath") }
                .accessibilityIdentifier("settings.sync")

            MacBackupSettingsView(model: model)
                .tabItem { Label(mLocalized("settings.backup", "备份"), systemImage: "externaldrive") }
                .accessibilityIdentifier("settings.backup")

            MacSecuritySettingsView(model: model, settings: model.settings)
                .tabItem { Label(mLocalized("settings.security", "安全"), systemImage: "lock.shield") }
                .accessibilityIdentifier("settings.security")

            MacAboutSettingsView()
                .tabItem { Label(mLocalized("settings.about", "关于"), systemImage: "info.circle") }
                .accessibilityIdentifier("settings.about")
        }
        .frame(width: 620, height: 580)
    }
}

// MARK: - General

struct MacGeneralSettingsView: View {
    @Bindable var model: MacAppModel

    var body: some View {
        Form {
            Section {
                LabeledContent(mLocalized("settings.language", "界面语言")) {
                    Text(mLocalized("settings.language.value", "跟随系统（简体中文 / English）"))
                        .foregroundStyle(.secondary)
                }
                LabeledContent(mLocalized("settings.startup", "启动位置")) {
                    Text(mLocalized("settings.startup.value", "回到上次打开的日记本"))
                        .foregroundStyle(.secondary)
                }
                LabeledContent(mLocalized("settings.editor", "编辑器")) {
                    Text(mLocalized("settings.editor.value", "系统字体 · 原生文本编辑"))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(mLocalized("settings.appearance", "界面"))
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(mLocalized("settings.library.location", "日记库文件"))
                        .font(.callout)
                    Text(databasePath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                    Button(mLocalized("settings.library.reveal", "在 Finder 中显示")) {
                        revealLibrary()
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 2)

                Text(mLocalized("settings.localOnly.note", "日记正文只保存在这台 Mac 上；开启 WebDAV 同步后，云端保存的是逐条加密后的内容。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(mLocalized("settings.data", "数据"))
            }

            Section {
                LabeledContent(mLocalized("settings.version", "版本"), value: MacAppInfo.version)
                LabeledContent(mLocalized("settings.bundleID", "Bundle ID"), value: "com.udalink.udiary")
                LabeledContent(mLocalized("settings.system", "系统要求"), value: "macOS 14 或更高")
            } header: {
                Text(mLocalized("settings.aboutApp", "关于予记"))
            }
        }
        .formStyle(.grouped)
    }

    private var databasePath: String {
        (try? DiaryStore.defaultDatabaseURL().path) ?? "~/Library/Application Support/UDiary/udiary.sqlite"
    }

    private func revealLibrary() {
        guard let url = try? DiaryStore.defaultDatabaseURL() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

// MARK: - Sync

struct MacSyncSettingsView: View {
    @Bindable var model: MacAppModel
    @Bindable var settings: MacSettingsStore

    @State private var testing = false
    @State private var testMessage: String?
    @State private var testSucceeded = false

    var body: some View {
        Form {
            Section {
                TextField(mLocalized("sync.server", "服务器地址"), text: $settings.serverURL)
                    .textContentType(.URL)
                TextField(mLocalized("sync.account", "账号"), text: $settings.username)
                    .textContentType(.username)
                SecureField(mLocalized("sync.password", "应用密码"), text: $settings.password)
                TextField(mLocalized("sync.root", "云端目录"), text: $settings.rootPath)
                Text(mLocalized("sync.webdav.note", "坚果云用户请填写 WebDAV 地址和应用密码，不要使用登录密码。应用密码只保存在本机钥匙串。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("WebDAV")
            }

            Section {
                HStack(spacing: 12) {
                    Button {
                        Task { await testConnection() }
                    } label: {
                        if testing {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(mLocalized("sync.test", "测试连接"))
                        }
                    }
                    .disabled(testing || !settings.isSyncConfigured)

                    if let testMessage {
                        Label(testMessage, systemImage: testSucceeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(testSucceeded ? MacTheme.accent : Color.red)
                    }
                }
            } header: {
                Text(mLocalized("sync.connection", "连接"))
            }

            Section {
                HStack(spacing: 12) {
                    Button {
                        Task { await model.syncNow() }
                    } label: {
                        if model.isSyncing {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(mLocalized("sync.now", "立即同步"))
                        }
                    }
                    .disabled(model.isSyncing || !settings.isSyncConfigured)

                    syncStatusView
                }

                LabeledContent(mLocalized("sync.last", "上次同步")) {
                    Text(settings.lastSyncAt.map { MacDateText.full($0) } ?? mLocalized("sync.never", "还没有同步过"))
                        .foregroundStyle(.secondary)
                }

                Text(mLocalized("sync.auto.note", "启动予记和切回窗口时会自动同步，也可以随时按 ⌘R。云端冲突会保留两份，不会静默覆盖。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(mLocalized("sync.title", "同步"))
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var syncStatusView: some View {
        switch model.syncStatus {
        case .idle:
            EmptyView()
        case let .running(message):
            HStack(spacing: 5) {
                ProgressView().controlSize(.small)
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        case let .success(message):
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(MacTheme.accent)
        case let .failure(message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    private func testConnection() async {
        testing = true
        testMessage = nil
        defer { testing = false }
        do {
            try await model.testConnection()
            testSucceeded = true
            testMessage = mLocalized("sync.test.ok", "连接成功")
        } catch {
            testSucceeded = false
            testMessage = model.errorText(error)
        }
    }
}

// MARK: - Backup

struct MacBackupSettingsView: View {
    @Bindable var model: MacAppModel

    @State private var passphrase = ""
    @State private var busy = false
    @State private var message: String?
    @State private var errorText: String?
    @State private var lastExportURL: URL?

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(mLocalized("backup.export.title", "导出一份加密备份"))
                        .font(.callout.weight(.medium))
                    Text(mLocalized("backup.export.note", "整个日记库打包成一个 .udiary 文件，用日记密码加密。可以放到移动硬盘或另一台设备。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button(mLocalized("backup.export", "导出备份…")) { exportBackup() }
                            .disabled(busy)
                        if let lastExportURL {
                            Button(mLocalized("settings.reveal", "在 Finder 中显示")) {
                                NSWorkspace.shared.activateFileViewerSelecting([lastExportURL])
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text(mLocalized("backup.export.section", "导出"))
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(mLocalized("backup.import.title", "从备份合并恢复"))
                        .font(.callout.weight(.medium))
                    Text(mLocalized("backup.import.note", "选择 .udiary 文件并输入备份时的日记密码。已有的日记不会被删除，按更新时间合并。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    SecureField(mLocalized("backup.passphrase.placeholder", "日记密码"), text: $passphrase)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)

                    Button(mLocalized("backup.import.choose", "选择备份并导入…")) { importBackup() }
                        .disabled(busy || passphrase.isEmpty)
                }
                .padding(.vertical, 2)
            } header: {
                Text(mLocalized("backup.import.section", "导入"))
            }

            if message != nil || errorText != nil {
                Section {
                    if let message {
                        Label(message, systemImage: "checkmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(MacTheme.accent)
                            .textSelection(.enabled)
                    }
                    if let errorText {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func exportBackup() {
        errorText = nil
        message = nil
        let panel = NSSavePanel()
        panel.title = mLocalized("backup.export", "导出备份…")
        panel.nameFieldStringValue = (model.backupFileName() as NSString).deletingPathExtension
        panel.allowedContentTypes = [UTType(filenameExtension: "udiary") ?? .data]
        panel.allowsOtherFileTypes = false
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.pathExtension.lowercased() != "udiary" {
            url = url.appendingPathExtension("udiary")
        }
        busy = true
        defer { busy = false }
        do {
            let count = try model.exportBackup(to: url)
            lastExportURL = url
            message = String(format: mLocalized("backup.export.done", "已导出 %d 篇日记。"), count)
        } catch {
            errorText = model.errorText(error)
        }
    }

    private func importBackup() {
        guard !passphrase.isEmpty else { return }
        errorText = nil
        message = nil
        let panel = NSOpenPanel()
        panel.title = mLocalized("backup.import.choose", "选择备份并导入…")
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "udiary") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        defer { busy = false }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let report = try model.importBackup(from: url, passphrase: passphrase)
            message = String(
                format: mLocalized("backup.import.report", "新增日记 %d 篇，更新 %d 篇，跳过 %d 篇；新增日记本 %d 个，合并标签 %d 个。"),
                report.entriesAdded, report.entriesUpdated, report.entriesSkipped,
                report.notebooksAdded, report.tagsMerged
            )
            passphrase = ""
        } catch {
            errorText = model.errorText(error)
        }
    }
}

// MARK: - Security

struct MacSecuritySettingsView: View {
    @Bindable var model: MacAppModel
    @Bindable var settings: MacSettingsStore

    var body: some View {
        Form {
            Section {
                Toggle(mLocalized("settings.security.appLock", "离开时自动锁定"), isOn: $settings.appLockEnabled)
                    .toggleStyle(.switch)

                Picker(mLocalized("settings.security.autoLock", "无操作后锁定"), selection: $settings.autoLockMinutes) {
                    Text(mLocalized("mac.autoLock.one", "1 分钟")).tag(1)
                    Text(mLocalized("mac.autoLock.five", "5 分钟")).tag(5)
                    Text(mLocalized("mac.autoLock.fifteen", "15 分钟")).tag(15)
                    Text(mLocalized("mac.autoLock.thirty", "30 分钟")).tag(30)
                    Text(mLocalized("mac.autoLock.never", "永不")).tag(0)
                }
                .disabled(!settings.appLockEnabled)

                Toggle(mLocalized("settings.security.touchID", "允许用 Touch ID 解锁"), isOn: $settings.touchIDEnabled)
                    .toggleStyle(.switch)
                    .disabled(!settings.appLockEnabled || !model.isTouchIDAvailable)

                if !model.isTouchIDAvailable {
                    Text(mLocalized("settings.security.noTouchID", "这台 Mac 未配置可用的 Touch ID。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(mLocalized("settings.security.lock", "锁定"))
            }

            Section {
                Text(mLocalized("settings.security.coldStart", "冷启动必须输入日记密码。Touch ID 只用于 App 运行期间、自动锁定后的快速解锁；密钥不会写入磁盘，退出或重启后失效。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(mLocalized("settings.security.note", "说明"))
            }

            Section {
                Button(mLocalized("settings.security.lockNow", "立即锁定…")) {
                    NSApp.keyWindow?.close()
                    if settings.appLockEnabled {
                        model.lockUI()
                    } else {
                        model.lockVault()
                    }
                }
                .disabled(model.launchState != .ready)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - About

struct MacAboutSettingsView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 76, height: 76)
                .padding(.top, 24)

            Text(mLocalized("app.name", "予记"))
                .font(.system(size: 24, weight: .medium))
            Text("UDiary " + MacAppInfo.version)
                .font(.callout)
                .foregroundStyle(.secondary)

            Text(mLocalized("about.tagline", "写给自己的，留在自己手里。"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Divider()
                .frame(width: 300)
                .padding(.vertical, 4)

            VStack(spacing: 6) {
                Text(mLocalized("about.localFirst", "本地优先 · 端到端加密 · 不需要账号"))
                    .font(.caption)
                Link("github.com/UDaLink/UDiary", destination: URL(string: "https://github.com/UDaLink/UDiary")!)
                    .font(.caption)
                Text("© 2026 UDaLink")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Text(mLocalized("about.thirdParty", "只使用 Apple 系统框架，没有第三方运行时依赖。"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
