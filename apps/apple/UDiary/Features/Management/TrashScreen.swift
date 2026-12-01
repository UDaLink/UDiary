import SwiftUI
import UDiaryDomain

struct TrashScreen: View {
    @Environment(AppModel.self) private var model

    @State private var pendingDelete: DiaryEntry?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if model.trashEntries.isEmpty {
                    EmptyStateView(
                        symbol: "trash",
                        title: localized("trash.empty.title", "回收站是空的"),
                        message: localized("trash.empty.message", "删除的日记会在这里保留 30 天。")
                    )
                    .padding(.top, 60)
                } else {
                    Text(localized("trash.intro", "删除的日记和日记本会保留 30 天，之后自动清除。恢复后原样回到原来的位置。"))
                        .font(Theme.ui(12))
                        .lineSpacing(3)
                        .foregroundStyle(Theme.secondaryInk)
                        .padding(.bottom, 4)

                    ForEach(model.trashEntries) { entry in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(DateText.day(entry.datedAt))
                                        .font(Theme.ui(12, weight: .medium))
                                        .foregroundStyle(Theme.ink)
                                    Text(remainingText(entry))
                                        .font(Theme.ui(10))
                                        .foregroundStyle(Theme.secondaryInk)
                                }
                                Text(entry.body.isEmpty ? localized("conflicts.emptyBody", "（空白）") : entry.body)
                                    .font(Theme.body(14))
                                    .lineSpacing(3)
                                    .foregroundStyle(Theme.secondaryInk)
                                    .lineLimit(2)
                            }

                            Spacer(minLength: 6)

                            VStack(spacing: 6) {
                                Button(localized("trash.restore", "恢复")) {
                                    model.restoreFromTrash(entry.id)
                                }
                                .font(Theme.ui(11, weight: .medium))
                                .foregroundStyle(Theme.accent)

                                Button(localized("trash.deleteForever", "彻底删除")) {
                                    pendingDelete = entry
                                }
                                .font(Theme.ui(10))
                                .foregroundStyle(Theme.danger.opacity(0.8))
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
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.vertical, 18)
        }
        .background(Theme.paper)
        .navigationTitle(localized("management.trash", "最近删除"))
        .navigationBarTitleDisplayMode(.inline)
        .task { model.loadTrash() }
        .confirmationDialog(
            localized("trash.deleteForever.title", "彻底删除这篇日记？"),
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(localized("trash.deleteForever", "彻底删除"), role: .destructive) {
                if let entry = pendingDelete {
                    model.permanentlyDelete(entry.id)
                }
                pendingDelete = nil
            }
            Button(localized("common.cancel", "取消"), role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            Text(localized("trash.deleteForever.message", "这个操作无法撤销。"))
        }
    }

    private func remainingText(_ entry: DiaryEntry) -> String {
        guard let deletedAt = entry.deletedAt else { return "" }
        let days = 30 - Calendar.current.dateComponents([.day], from: deletedAt, to: Date()).day!
        return String(format: localized("trash.remaining", "还剩 %d 天"), max(0, days))
    }
}
