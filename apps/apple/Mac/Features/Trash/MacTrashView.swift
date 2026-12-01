import SwiftUI
import UDiaryDomain

struct MacTrashView: View {
    @Bindable var model: MacAppModel
    @Environment(\.dismiss) private var dismiss

    @State private var permanentlyDeleting: EntryID?

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(mLocalized("trash.title", "最近删除"))
                    .font(.title3.weight(.semibold))
                Text("\(model.trashEntries.count) " + mLocalized("mac.entries.count", "篇"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(mLocalized("common.done", "完成")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider()

            if model.trashEntries.isEmpty {
                ContentUnavailableView(
                    mLocalized("trash.empty.title", "回收站是空的"),
                    systemImage: "trash",
                    description: Text(mLocalized("trash.empty.message", "删掉的日记会在这里保留 30 天。"))
                )
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.trashEntries) { entry in
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(MacDateText.full(entry.datedAt))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(entry.body.isEmpty ? mLocalized("mac.entry.blank", "空白日记") : EntryFormatting.excerpt(from: entry.body, limit: 180))
                                    .font(.system(size: 13))
                                    .lineLimit(2)
                                Text(String(
                                    format: mLocalized("trash.remaining", "还有 %d 天可恢复"),
                                    MacDateText.trashRemaining(entry.deletedAt ?? Date())
                                ))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            }
                            Spacer(minLength: 8)
                            Button(mLocalized("trash.restore", "恢复")) {
                                model.restoreFromTrash(entry.id)
                            }
                            .controlSize(.small)
                            Button(mLocalized("trash.deleteForever", "永久删除"), role: .destructive) {
                                permanentlyDeleting = entry.id
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(minWidth: 660, minHeight: 460)
        .task { model.loadTrash() }
        .confirmationDialog(
            mLocalized("trash.deleteForever.title", "永久删除这篇日记？"),
            isPresented: Binding(
                get: { permanentlyDeleting != nil },
                set: { if !$0 { permanentlyDeleting = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(mLocalized("trash.deleteForever", "永久删除"), role: .destructive) {
                if let id = permanentlyDeleting {
                    model.permanentlyDelete(id)
                }
                permanentlyDeleting = nil
            }
            Button(mLocalized("common.cancel", "取消"), role: .cancel) { permanentlyDeleting = nil }
        } message: {
            Text(mLocalized("trash.deleteForever.message", "删除后无法恢复，也不会再出现在同步里。"))
        }
    }
}
