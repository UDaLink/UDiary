import SwiftUI

struct MacUnlockView: View {
    @Bindable var model: MacAppModel

    @State private var passphrase = ""
    @State private var errorText: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .padding(.bottom, 18)

            Text(mLocalized("app.name", "予记"))
                .font(.system(size: 26, weight: .medium))

            Text(mLocalized("mac.unlock.subtitle", "输入日记密码解锁"))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .padding(.top, 6)

            VStack(spacing: 10) {
                SecureField(mLocalized("unlock.placeholder", "日记密码"), text: $passphrase)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .focused($focused)
                    .onSubmit(unlock)
                    .accessibilityIdentifier("mac.unlockPassword")

                if let errorText {
                    Text(errorText)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }

                Button(action: unlock) {
                    Group {
                        if busy {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(mLocalized("unlock.action", "解锁"))
                        }
                    }
                    .frame(width: 300)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(busy)
            }
            .frame(width: 300)
            .padding(.top, 24)

            Text(mLocalized("mac.unlock.hint", "密钥只存在于内存中；退出 App 或重启 Mac 后需要重新输入密码。"))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(width: 380)
                .padding(.top, 20)

            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { focused = true }
    }

    private func unlock() {
        guard !busy, !passphrase.isEmpty else { return }
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            try model.unlock(passphrase: passphrase)
        } catch {
            errorText = mLocalized("unlock.error", "密码不对，再试一次。")
            passphrase = ""
        }
    }
}

struct MacLockOverlay: View {
    @Bindable var model: MacAppModel

    @State private var passphrase = ""
    @State private var errorText: String?
    @State private var authenticating = false
    @State private var didTryBiometric = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(MacTheme.accent)

                Text(mLocalized("lock.subtitle", "日记已上锁"))
                    .font(.title3.weight(.medium))
                Text(mLocalized("mac.lock.hint", "用 Touch ID 或日记密码继续"))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                SecureField(mLocalized("unlock.placeholder", "日记密码"), text: $passphrase)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                    .focused($focused)
                    .onSubmit(unlockWithPassword)
                    .accessibilityIdentifier("mac.lockPassword")

                if let errorText {
                    Text(errorText)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .frame(width: 300)
                }

                HStack(spacing: 10) {
                    Button(action: unlockWithPassword) {
                        Text(mLocalized("unlock.action", "解锁"))
                            .frame(width: 90)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(passphrase.isEmpty)

                    if model.settings.touchIDEnabled, model.isTouchIDAvailable {
                        Button {
                            Task { await unlockWithBiometrics() }
                        } label: {
                            Label(mLocalized("mac.lock.touchID", "Touch ID"), systemImage: "touchid")
                        }
                        .disabled(authenticating)
                    }
                }
            }
            .padding(32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 24, y: 8)
        }
        .task {
            guard !didTryBiometric else { return }
            didTryBiometric = true
            if model.settings.touchIDEnabled, model.isTouchIDAvailable {
                await unlockWithBiometrics()
            } else {
                focused = true
            }
        }
    }

    private func unlockWithPassword() {
        guard !passphrase.isEmpty else { return }
        do {
            try model.unlockForAppLock(passphrase: passphrase)
            passphrase = ""
            errorText = nil
        } catch {
            errorText = mLocalized("unlock.error", "密码不对，再试一次。")
            passphrase = ""
        }
    }

    private func unlockWithBiometrics() async {
        guard !authenticating else { return }
        authenticating = true
        defer { authenticating = false }
        do {
            try await model.unlockUIWithTouchID()
            errorText = nil
        } catch {
            errorText = mLocalized("mac.lock.touchIDFailed", "Touch ID 未通过，可以输入日记密码。")
            focused = true
        }
    }
}
