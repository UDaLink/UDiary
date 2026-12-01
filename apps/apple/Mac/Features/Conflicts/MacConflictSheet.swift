import SwiftUI
import UDiaryStorage

struct MacConflictSheet: View {
    @Bindable var model: MacAppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(mLocalized("conflict.title", "同步冲突"))
                    .font(.title3.weight(.semibold))
                Text("\(model.openConflicts.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(mLocalized("common.done", "完成")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider()

            if model.openConflicts.isEmpty {
                ContentUnavailableView(
                    mLocalized("conflicts.empty.title", "没有待处理的冲突"),
                    systemImage: "checkmark.circle",
                    description: Text(mLocalized("conflicts.empty.message", "本机和云端已经一致。"))
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(model.openConflicts) { conflict in
                            MacConflictCard(model: model, conflict: conflict)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(minWidth: 780, minHeight: 540)
        .task { model.reload() }
    }
}

struct MacConflictCard: View {
    @Bindable var model: MacAppModel
    let conflict: ConflictRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MacDateText.full(conflict.local.datedAt))
                    .font(.callout.weight(.medium))
                Text(String(format: mLocalized("conflict.detected", "检测于 %@"), MacDateText.relative(conflict.createdAt)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            HStack(alignment: .top, spacing: 12) {
                side(
                    title: mLocalized("conflicts.local", "本机版本"),
                    subtitle: conflict.local.updatedAt.formatted(date: .abbreviated, time: .shortened),
                    body: conflict.local.body,
                    keep: .local
                )
                side(
                    title: mLocalized("conflicts.remote", "云端版本"),
                    subtitle: conflict.remote.updatedAt.formatted(date: .abbreviated, time: .shortened),
                    body: conflict.remote.body,
                    keep: .remote
                )
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }

    private func side(title: String, subtitle: String, body: String, keep: ConflictSide) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                Text(body.isEmpty ? mLocalized("mac.entry.blank", "空白日记") : body)
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(minHeight: 110, maxHeight: .infinity)
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))

            Button {
                model.resolve(conflict, keep: keep)
            } label: {
                Text(keep == .local
                     ? mLocalized("conflicts.keepLocal", "保留本机版本")
                     : mLocalized("conflicts.keepRemote", "保留云端版本"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(keep == .local ? MacTheme.accent : Color.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
