import SwiftUI

struct ManagementScreen: View {
    @Environment(AppModel.self) private var model
    @Binding var path: [ManagementRoute]

    var body: some View {
        @Bindable var settings = model.settings
        return NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    syncSection
                    dataSection
                    securitySection(appLock: $settings.appLockEnabled)
                    aboutSection
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 16)
                .padding(.bottom, 110)
            }
            .background(Theme.paper)
            .navigationTitle(localized("management.title", "管理"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ManagementRoute.self) { route in
                switch route {
                case .sync: SyncSettingsScreen()
                case .backup: BackupScreen()
                case .trash: TrashScreen()
                case .conflicts: ConflictsScreen()
                case .about: AboutScreen()
                case .licenses: LicensesScreen()
                    }
            }
        }
    }

    private var syncSection: some View {
        section(localized("management.section.sync", "同步")) {
            NavigationLink(value: ManagementRoute.sync) {
                row(
                    icon: "arrow.triangle.2.circlepath",
                    title: localized("management.sync", "WebDAV 同步"),
                    subtitle: syncSubtitle,
                    accessory: model.settings.isSyncConfigured ? localized("management.configured", "已配置") : localized("management.notConfigured", "未配置")
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var dataSection: some View {
        section(localized("management.section.data", "数据")) {
            NavigationLink(value: ManagementRoute.backup) {
                row(
                    icon: "externaldrive",
                    title: localized("management.backup", "备份与恢复"),
                    subtitle: localized("management.backup.subtitle", "导出加密 .udiary 备份包"),
                    accessory: nil
                )
            }
            .buttonStyle(.plain)

            NavigationLink(value: ManagementRoute.trash) {
                row(
                    icon: "trash",
                    title: localized("management.trash", "最近删除"),
                    subtitle: localized("management.trash.subtitle", "删除的日记保留 30 天"),
                    accessory: nil
                )
            }
            .buttonStyle(.plain)

            NavigationLink(value: ManagementRoute.conflicts) {
                row(
                    icon: "exclamationmark.triangle",
                    title: localized("management.conflicts", "冲突"),
                    subtitle: localized("management.conflicts.subtitle", "多端同时修改时保留的两个版本"),
                    accessory: model.openConflicts.isEmpty ? nil : "\(model.openConflicts.count)"
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func securitySection(appLock: Binding<Bool>) -> some View {
        section(localized("management.section.security", "安全")) {
            HStack {
                row(
                    icon: "faceid",
                    title: localized("management.appLock", "App 锁"),
                    subtitle: localized("management.appLock.subtitle", "回到前台时用 Face ID 解锁界面"),
                    accessory: nil,
                    discloses: false
                )
                Toggle("", isOn: appLock)
                    .labelsHidden()
                    .tint(Theme.accent)
            }

            Button {
                model.lockVault()
            } label: {
                row(
                    icon: "lock",
                    title: localized("management.lockNow", "立即锁定日记库"),
                    subtitle: localized("management.lockNow.subtitle", "需要重新输入日记密码"),
                    accessory: nil,
                    discloses: false
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var aboutSection: some View {
        section(localized("management.section.about", "关于")) {
            NavigationLink(value: ManagementRoute.about) {
                row(
                    icon: "info.circle",
                    title: localized("management.about", "关于予记"),
                    subtitle: "UDiary \(AppInfo.version)",
                    accessory: nil
                )
            }
            .buttonStyle(.plain)

            NavigationLink(value: ManagementRoute.licenses) {
                row(
                    icon: "doc.text",
                    title: localized("management.licenses", "开源许可"),
                    subtitle: "MIT · Argon2 · SQLite",
                    accessory: nil
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var syncSubtitle: String {
        switch model.syncStatus {
        case .idle:
            if let last = model.settings.lastSyncAt {
                return localized("management.lastSync", "上次同步") + " " + DateText.relative(last)
            }
            return localized("management.sync.subtitle", "坚果云 WebDAV · 端到端加密")
        case let .running(message):
            return message
        case let .success(message):
            return message
        case let .failure(message):
            return message
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: title)
            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .stroke(Theme.separator, lineWidth: 0.8)
            )
        }
    }

    private func row(
        icon: String,
        title: String,
        subtitle: String?,
        accessory: String?,
        discloses: Bool = true
    ) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(Theme.accent)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Theme.ui(15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(Theme.ui(11))
                        .foregroundStyle(Theme.secondaryInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if let accessory {
                Text(accessory)
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.secondaryInk)
                    .padding(.horizontal, accessory.count > 2 ? 8 : 0)
                    .padding(.vertical, accessory.count > 2 ? 3 : 0)
                    .background(
                        Capsule().fill(accessory.count > 2 ? Theme.accent.opacity(0.12) : Color.clear)
                    )
            }

            if discloses {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.secondaryInk.opacity(0.5))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

enum ManagementRoute: Hashable {
    case sync
    case backup
    case trash
    case conflicts
    case about
    case licenses
}

enum AppInfo {
    static var version: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
