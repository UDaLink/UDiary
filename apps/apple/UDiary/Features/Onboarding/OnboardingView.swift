import SwiftUI
import UDiarySync

struct OnboardingView: View {
    @Environment(AppModel.self) private var model

    @State private var passphrase = ""
    @State private var confirmation = ""
    @State private var errorText: String?
    @State private var busy = false
    @State private var showRestore = false

    var body: some View {
        ZStack {
            PaperBackground()

            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 40)

                    VStack(spacing: 10) {
                        Text("予记")
                            .font(.system(size: 46, weight: .light, design: .serif))
                            .foregroundStyle(Theme.ink)
                        Text("UDiary")
                            .font(.system(size: 11, weight: .regular, design: .serif))
                            .tracking(5)
                            .foregroundStyle(Theme.secondaryInk)
                    }

                    Text(localized("onboarding.tagline", "写给自己的，留在自己手里。"))
                        .font(Theme.body(15))
                        .foregroundStyle(Theme.secondaryInk)
                        .padding(.top, 14)

                    VStack(alignment: .leading, spacing: 14) {
                        Text(localized("onboarding.setup.title", "先给日记库设一个密码"))
                            .font(Theme.ui(13, weight: .semibold))
                            .foregroundStyle(Theme.ink)

                        SecureField(localized("onboarding.passphrase", "日记密码（至少 6 位）"), text: $passphrase)
                            .textContentType(.newPassword)
                            .font(Theme.ui(15))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 13)
                            .background(fieldBackground)

                        SecureField(localized("onboarding.confirm", "再输一次"), text: $confirmation)
                            .textContentType(.newPassword)
                            .font(Theme.ui(15))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 13)
                            .background(fieldBackground)

                        if let errorText {
                            Text(errorText)
                                .font(Theme.ui(11))
                                .foregroundStyle(Theme.danger)
                        }

                        Text(localized("onboarding.warning", "这个密码用来加密云端备份和导出文件。它只存在于你的记忆里，忘记后谁都无法恢复。建议现在就记到密码管理器里。"))
                            .font(Theme.ui(11))
                            .lineSpacing(3)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                    .padding(.top, 34)
                    .padding(.horizontal, 2)

                    Button {
                        createLibrary()
                    } label: {
                        if busy {
                            ProgressView().tint(Theme.paper)
                        } else {
                            Text(localized("onboarding.start", "开始写日记"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 24)
                    .disabled(busy)

                    Button {
                        showRestore = true
                    } label: {
                        Text(localized("onboarding.restore", "我已经有云端备份"))
                            .font(Theme.ui(12))
                            .foregroundStyle(Theme.accent)
                            .padding(.vertical, 12)
                    }

                    Spacer(minLength: 30)
                }
                .padding(.horizontal, 28)
            }
        }
        .sheet(isPresented: $showRestore) {
            RestoreLibrarySheet()
                .environment(model)
        }
    }

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Theme.card)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.separator, lineWidth: 0.8)
            )
    }

    private func createLibrary() {
        errorText = nil
        let trimmed = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 6 else {
            errorText = localized("onboarding.error.short", "密码至少 6 位。")
            return
        }
        guard passphrase == confirmation else {
            errorText = localized("onboarding.error.mismatch", "两次输入的密码不一致。")
            return
        }
        busy = true
        do {
            try model.completeSetup(passphrase: passphrase)
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        busy = false
    }
}

struct RestoreLibrarySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var server = "https://dav.jianguoyun.com/dav/"
    @State private var account = ""
    @State private var password = ""
    @State private var root = "UDiary/v1"
    @State private var passphrase = ""
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(localized("restore.intro", "输入原来那台设备用的 WebDAV 配置和日记密码。予记会先读取云端的密钥参数，验证密码后把日记合并到这台设备。"))
                        .font(Theme.ui(12))
                        .lineSpacing(4)
                        .foregroundStyle(Theme.secondaryInk)
                        .padding(.bottom, 4)

                    field(localized("sync.server", "服务器地址"), text: $server, keyboard: .URL)
                    field(localized("sync.account", "账号（坚果云邮箱）"), text: $account, keyboard: .emailAddress)
                    secureField(localized("sync.password", "应用密码"), text: $password)
                    field(localized("sync.root", "云端目录"), text: $root)
                    secureField(localized("restore.passphrase", "日记密码"), text: $passphrase)

                    if let errorText {
                        Text(errorText)
                            .font(Theme.ui(12))
                            .foregroundStyle(Theme.danger)
                    }

                    Button {
                        Task { await restore() }
                    } label: {
                        if busy {
                            ProgressView().tint(Theme.paper)
                        } else {
                            Text(localized("restore.action", "从云端恢复"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy)
                    .padding(.top, 8)
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.paper)
            .navigationTitle(localized("restore.title", "从云端恢复"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(localized("common.cancel", "取消")) { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func restore() async {
        guard let url = URL(string: server), !account.isEmpty, !password.isEmpty, !passphrase.isEmpty else {
            errorText = localized("restore.error.fields", "请把服务器、账号、应用密码和日记密码都填上。")
            return
        }
        busy = true
        errorText = nil
        do {
            let configuration = WebDAVConfiguration(
                baseURL: url,
                username: account,
                password: password,
                rootPath: root.isEmpty ? "UDiary/v1" : root
            )
            _ = try await model.restoreLibrary(configuration: configuration, passphrase: passphrase)
            dismiss()
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        busy = false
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
        }
    }
}
