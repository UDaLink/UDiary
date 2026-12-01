import SwiftUI
import UDiaryDomain
import UDiaryStorage

struct ConflictsScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if model.openConflicts.isEmpty {
                    EmptyStateView(
                        symbol: "checkmark.circle",
                        title: localized("conflicts.empty.title", "没有待处理的冲突"),
                        message: localized("conflicts.empty.message", "两台设备改到同一条日记时，两个版本都会留在这里，由你决定。")
                    )
                    .padding(.top, 60)
                } else {
                    Text(localized("conflicts.intro", "这些日记在两台设备上被同时修改。系统已保留较新的版本，另一个版本在这里等你确认。"))
                        .font(Theme.ui(12))
                        .lineSpacing(3)
                        .foregroundStyle(Theme.secondaryInk)
                        .padding(.bottom, 4)

                    ForEach(model.openConflicts) { conflict in
                        conflictCard(conflict)
                    }
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.vertical, 18)
        }
        .background(Theme.paper)
        .navigationTitle(localized("management.conflicts", "冲突"))
        .navigationBarTitleDisplayMode(.inline)
        .task { model.reload() }
    }

    private func conflictCard(_ conflict: ConflictRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(DateText.full(conflict.createdAt))
                    .font(Theme.ui(11))
                    .foregroundStyle(Theme.secondaryInk)
                Spacer()
                Text(localized("conflicts.current", "当前保留：") + (conflict.applied == .local
                     ? localized("conflicts.local", "本地版本")
                     : localized("conflicts.remote", "云端版本")))
                    .font(Theme.ui(10))
                    .foregroundStyle(Theme.accent)
            }

            versionBlock(
                title: localized("conflicts.localVersion", "本地版本"),
                date: conflict.local.updatedAt,
                body: conflict.local.body,
                isCurrent: conflict.applied == .local
            )

            versionBlock(
                title: localized("conflicts.remoteVersion", "云端版本"),
                date: conflict.remote.updatedAt,
                body: conflict.remote.body,
                isCurrent: conflict.applied == .remote
            )

            HStack(spacing: 8) {
                Button(localized("conflicts.keepLocal", "保留本地")) {
                    model.resolve(conflict, keep: .local)
                }
                .buttonStyle(PrimaryButtonStyle(filled: false))

                Button(localized("conflicts.keepRemote", "保留云端")) {
                    model.resolve(conflict, keep: .remote)
                }
                .buttonStyle(PrimaryButtonStyle(filled: false))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.separator, lineWidth: 0.8)
        )
    }

    private func versionBlock(title: String, date: Date, body: String, isCurrent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(title)
                    .font(Theme.ui(11, weight: .semibold))
                    .foregroundStyle(isCurrent ? Theme.accent : Theme.secondaryInk)
                Text(DateText.full(date))
                    .font(Theme.ui(10))
                    .foregroundStyle(Theme.secondaryInk.opacity(0.8))
                if isCurrent {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.accent)
                }
            }
            Text(body.isEmpty ? localized("conflicts.emptyBody", "（空白）") : body)
                .font(Theme.body(14))
                .lineSpacing(4)
                .foregroundStyle(Theme.ink)
                .lineLimit(6)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isCurrent ? Theme.accent.opacity(0.06) : Theme.paper)
        )
    }
}
