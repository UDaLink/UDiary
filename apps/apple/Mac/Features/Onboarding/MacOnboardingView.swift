import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UDiaryDomain
import UDiaryStorage
import UDiarySync

struct MacOnboardingView: View {
    @Bindable var model: MacAppModel
    @Binding var showRestoreBackup: Bool

    @State private var passphrase = ""
    @State private var confirmation = ""
    @State private var errorText: String?
    @State private var busy = false
    @State private var showRestoreCloud = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 84, height: 84)
                    .padding(.top, 48)

                Text(mLocalized("app.name", "予记"))
                    .font(.system(size: 30, weight: .medium))
                    .padding(.top, 16)
                Text("UDiary")
                    .font(.system(size: 11))
                    .tracking(4)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
                Text(mLocalized("onboarding.tagline", "写给自己的，留在自己手里。"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)

                VStack(alignment: .leading, spacing: 12) {
                    Text(mLocalized("onboarding.setup.title", "先给日记库设一个密码"))
                        .font(.system(size: 13, weight: .semibold))

                    SecureField(mLocalized("onboarding.passphrase", "日记密码（至少 6 位）"), text: $passphrase)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)

                    SecureField(mLocalized("onboarding.confirm", "再输一次"), text: $confirmation)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)

                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                    }

                    Text(mLocalized("onboarding.warning", "这个密码用来加密云端备份和导出文件。它只存在于你的记忆里，忘记后谁都无法恢复。建议现在就记到密码管理器里。"))
                        .font(.system(size: 11))
                        .lineSpacing(3)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 360)
                .padding(.top, 30)

                Button(action: createLibrary) {
                    Group {
                        if busy {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(mLocalized("onboarding.start", "开始写日记"))
                        }
                    }
                    .frame(width: 360)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(busy)
                .padding(.top, 20)

                HStack(spacing: 18) {
                    Button(mLocalized("mac.onboarding.restoreBackup", "从加密备份恢复…")) {
                        showRestoreBackup = true
                    }
                    Button(mLocalized("mac.onboarding.restoreCloud", "连接现有云端日记库…")) {
                        showRestoreCloud = true
                    }
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
                .padding(.top, 16)
                .padding(.bottom, 48)
            }
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showRestoreCloud) {
            MacRestoreCloudSheet(model: model, isPresented: $showRestoreCloud)
        }
    }

    private func createLibrary() {
        errorText = nil
        let trimmed = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 6 else {
            errorText = mLocalized("onboarding.error.short", "密码至少 6 位。")
            return
        }
        guard passphrase == confirmation else {
            errorText = mLocalized("onboarding.error.mismatch", "两次输入的密码不一致。")
            return
        }
        busy = true
        defer { busy = false }
        do {
            try model.completeSetup(passphrase: passphrase)
        } catch {
            errorText = model.errorText(error)
        }
    }
}

struct MacRestoreBackupSheet: View {
    @Bindable var model: MacAppModel
    @Binding var isPresented: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var url: URL?
    @State private var passphrase = ""
    @State private var errorText: String?
    @State private var busy = false
    @State private var finished = false
    @State private var report: DiaryStore.ImportReport?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(mLocalized("mac.restoreBackup.title", "从加密备份恢复"))
                .font(.title3.weight(.semibold))
            Text(mLocalized("mac.restoreBackup.intro", "选择之前从 iPhone 或 Mac 导出的 .udiary 文件。恢复会用备份里的密码解密，并把内容合并进当前空库。"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button(mLocalized("mac.restoreBackup.choose", "选择备份文件…")) { chooseFile() }
                Text(url?.lastPathComponent ?? mLocalized("mac.restoreBackup.none", "尚未选择"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            SecureField(mLocalized("backup.passphrase.placeholder", "日记密码"), text: $passphrase)
                .textFieldStyle(.roundedBorder)

            if let errorText {
                Text(errorText)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let report {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(MacTheme.accent)
                    Text(String(
                        format: mLocalized("backup.import.report", "新增日记 %d 篇，更新 %d 篇，跳过 %d 篇；新增日记本 %d 个，合并标签 %d 个。"),
                        report.entriesAdded, report.entriesUpdated, report.entriesSkipped,
                        report.notebooksAdded, report.tagsMerged
                    ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 4)

            HStack {
                Spacer()
                if finished {
                    Button(mLocalized("mac.restoreBackup.done", "开始使用")) {
                        isPresented = false
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button(mLocalized("common.cancel", "取消")) {
                        isPresented = false
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)

                    Button(mLocalized("mac.restoreBackup.action", "恢复")) { restore() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(busy || url == nil || passphrase.isEmpty)
                }
            }
        }
        .padding(22)
        .frame(width: 500)
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "udiary") ?? .data]
        if panel.runModal() == .OK {
            url = panel.url
            errorText = nil
        }
    }

    private func restore() {
        guard let url else { return }
        busy = true
        errorText = nil
        defer { busy = false }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            report = try model.restoreBackupForSetup(from: url, passphrase: passphrase)
            finished = true
        } catch {
            errorText = model.errorText(error)
        }
    }
}

struct MacRestoreCloudSheet: View {
    @Bindable var model: MacAppModel
    @Binding var isPresented: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var server = "https://dav.jianguoyun.com/dav/"
    @State private var account = ""
    @State private var password = ""
    @State private var root = "UDiary/v1"
    @State private var passphrase = ""
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(mLocalized("restore.title", "从云端恢复"))
                .font(.title3.weight(.semibold))
            Text(mLocalized("restore.intro", "输入原来那台设备用的 WebDAV 配置和日记密码。予记会先读取云端的密钥参数，验证密码后把日记合并到这台设备。"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            field(mLocalized("sync.server", "服务器地址"), text: $server)
            field(mLocalized("sync.account", "账号（坚果云邮箱）"), text: $account)
            secureField(mLocalized("sync.password", "应用密码"), text: $password)
            field(mLocalized("sync.root", "云端目录"), text: $root)
            secureField(mLocalized("restore.passphrase", "日记密码"), text: $passphrase)

            if let errorText {
                Text(errorText)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(mLocalized("common.cancel", "取消")) {
                    isPresented = false
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(mLocalized("restore.action", "从云端恢复")) {
                    Task { await restore() }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(busy)
            }
        }
        .padding(22)
        .frame(width: 520)
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func secureField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            SecureField(title, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func restore() async {
        guard let url = URL(string: server), !account.isEmpty, !password.isEmpty, !passphrase.isEmpty else {
            errorText = mLocalized("restore.error.fields", "请把服务器、账号、应用密码和日记密码都填上。")
            return
        }
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            let configuration = WebDAVConfiguration(
                baseURL: url,
                username: account,
                password: password,
                rootPath: root.isEmpty ? "UDiary/v1" : root
            )
            _ = try await model.restoreFromCloud(configuration: configuration, passphrase: passphrase)
            isPresented = false
            dismiss()
        } catch {
            errorText = model.errorText(error)
        }
    }
}
