import LocalAuthentication
import SwiftUI

struct UnlockView: View {
    @Environment(AppModel.self) private var model

    @State private var passphrase = ""
    @State private var errorText: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            PaperBackground()

            VStack(spacing: 0) {
                Spacer()

                Image(systemName: "lock")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(Theme.accent)
                    .padding(.bottom, 18)

                Text("予记")
                    .font(.system(size: 34, weight: .light, design: .serif))
                    .foregroundStyle(Theme.ink)

                Text(localized("unlock.subtitle", "输入日记密码继续"))
                    .font(Theme.body(14))
                    .foregroundStyle(Theme.secondaryInk)
                    .padding(.top, 8)

                VStack(spacing: 12) {
                    SecureField(localized("unlock.placeholder", "日记密码"), text: $passphrase)
                        .textContentType(.password)
                        .font(Theme.ui(16))
                        .multilineTextAlignment(.center)
                        .focused($focused)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.card)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(Theme.separator, lineWidth: 0.8)
                                )
                        )
                        .onSubmit(unlock)

                    if let errorText {
                        Text(errorText)
                            .font(Theme.ui(11))
                            .foregroundStyle(Theme.danger)
                    }

                    Button(action: unlock) {
                        if busy {
                            ProgressView().tint(Theme.paper)
                        } else {
                            Text(localized("unlock.action", "解锁"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy)
                }
                .padding(.top, 28)
                .padding(.horizontal, 36)

                Text(localized("unlock.hint", "密码只保存在你的记忆里，予记无法帮你找回。"))
                    .font(Theme.ui(10))
                    .foregroundStyle(Theme.secondaryInk.opacity(0.7))
                    .padding(.top, 22)
                    .padding(.horizontal, 40)
                    .multilineTextAlignment(.center)

                Spacer()
                Spacer()
            }
        }
        .onAppear { focused = true }
    }

    private func unlock() {
        guard !busy else { return }
        busy = true
        errorText = nil
        do {
            try model.unlock(passphrase: passphrase)
        } catch {
            errorText = localized("unlock.error", "密码不对，再试一次。")
            passphrase = ""
        }
        busy = false
    }
}

struct LockOverlay: View {
    @Environment(AppModel.self) private var model

    @State private var authenticating = false
    @State private var errorText: String?

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.accent)

                Text("予记")
                    .font(.system(size: 28, weight: .light, design: .serif))
                    .foregroundStyle(Theme.ink)

                Text(localized("lock.subtitle", "日记已上锁"))
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.secondaryInk)

                if let errorText {
                    Text(errorText)
                        .font(Theme.ui(11))
                        .foregroundStyle(Theme.danger)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }

                Button {
                    Task { await authenticate() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "faceid")
                        Text(localized("lock.action", "用 Face ID 解锁"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(filled: false))
                .padding(.horizontal, 60)
                .padding(.top, 8)
                .disabled(authenticating)
            }
        }
        .task { await authenticate() }
    }

    private func authenticate() async {
        guard !authenticating else { return }
        authenticating = true
        errorText = nil
        defer { authenticating = false }

        let context = LAContext()
        var policyError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError) else {
            errorText = localized("lock.unavailable", "这台设备没有可用的 Face ID 或设备密码。")
            return
        }
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: localized("lock.reason", "解锁予记")
            )
            if success {
                model.isAppLocked = false
            }
        } catch {
            errorText = localized("lock.failed", "没有通过验证，可以再试一次。")
        }
    }
}
