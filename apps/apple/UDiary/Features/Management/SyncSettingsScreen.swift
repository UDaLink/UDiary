import SwiftUI
import UDiarySync

struct SyncSettingsScreen: View {
    @Environment(AppModel.self) private var model

    @State private var testing = false
    @State private var testMessage: String?
    @State private var testSucceeded = false

    var body: some View {
        @Bindable var settings = model.settings

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                intro

                VStack(spacing: 12) {
                    field(localized("sync.server", "服务器地址"), text: $settings.serverURL, keyboard: .URL)
                    field(localized("sync.account", "账号（坚果云邮箱）"), text: $settings.username, keyboard: .emailAddress)
                    secureField(localized("sync.password", "应用密码"), text: $settings.password)
                    field(localized("sync.root", "云端目录"), text: $settings.rootPath)
                }

                hint

                VStack(spacing: 10) {
                    Button {
                        Task { await test() }
                    } label: {
                        if testing {
                            ProgressView().tint(Theme.accent)
                        } else {
                            Text(localized("sync.test", "测试连接"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(filled: false))
                    .disabled(testing)

                    Button {
                        Task { await model.syncNow() }
                    } label: {
                        if model.isSyncing {
                            ProgressView().tint(Theme.paper)
                        } else {
                            Text(localized("sync.now", "立即同步"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.isSyncing)
                }

                statusCard

                if let testMessage {
                    Text(testMessage)
                        .font(Theme.ui(12))
                        .foregroundStyle(testSucceeded ? Theme.accent : Theme.danger)
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.vertical, 18)
        }
        .background(Theme.paper)
        .navigationTitle(localized("management.sync", "WebDAV 同步"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(localized("sync.intro.title", "数据只存在你和你的网盘之间"))
                .font(Theme.bodyMedium(17))
                .foregroundStyle(Theme.ink)
            Text(localized("sync.intro.body", "所有日记在上传前都会用你的日记密码加密。坚果云只能看到一堆以 UUID 命名的密文文件，看不到日记本名、日期和内容。"))
                .font(Theme.ui(13))
                .lineSpacing(4)
                .foregroundStyle(Theme.secondaryInk)
        }
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(localized("sync.hint.title", "怎么拿应用密码"))
                .font(Theme.ui(12, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text(localized("sync.hint.body", "坚果云网页版 → 账户信息 → 安全选项 → 添加应用 → 生成一个专用密码。不要填登录密码。"))
                .font(Theme.ui(12))
                .lineSpacing(3)
                .foregroundStyle(Theme.secondaryInk)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.accent.opacity(0.07))
        )
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(localized("sync.status", "同步状态"))
                .font(Theme.ui(12, weight: .semibold))
                .foregroundStyle(Theme.secondaryInk)
            Text(statusText)
                .font(Theme.ui(13))
                .foregroundStyle(statusColor)
                .lineSpacing(3)
            if let last = model.settings.lastSyncAt {
                Text(localized("sync.last", "上次成功：") + DateText.full(last))
                    .font(Theme.ui(11))
                    .foregroundStyle(Theme.secondaryInk)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.separator, lineWidth: 0.8)
        )
    }

    private var statusText: String {
        switch model.syncStatus {
        case .idle:
            return localized("sync.idle", "还没有同步过")
        case let .running(message):
            return message
        case let .success(message):
            return localized("sync.success", "同步完成") + " · " + message
        case let .failure(message):
            return message
        }
    }

    private var statusColor: Color {
        if case .failure = model.syncStatus { return Theme.danger }
        return Theme.ink
    }

    private func field(_ title: String, text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(Theme.ui(11, weight: .medium))
                .foregroundStyle(Theme.secondaryInk)
            TextField(title, text: text)
                .font(Theme.ui(15))
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Theme.separator, lineWidth: 0.8)
                )
        }
    }

    private func secureField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(Theme.ui(11, weight: .medium))
                .foregroundStyle(Theme.secondaryInk)
            SecureField(title, text: text)
                .font(Theme.ui(15))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Theme.separator, lineWidth: 0.8)
                )
        }
    }

    private func test() async {
        testing = true
        testMessage = nil
        do {
            try await model.testConnection()
            testSucceeded = true
            testMessage = localized("sync.test.success", "连接成功，账号和应用密码可用。")
        } catch {
            testSucceeded = false
            testMessage = (error as? CustomStringConvertible)?.description ?? error.localizedDescription
        }
        testing = false
    }
}
