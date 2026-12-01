import SwiftUI
import UDiaryDomain

struct NotebooksScreen: View {
    @Environment(AppModel.self) private var model

    var onCompose: () -> Void
    var onEdit: (DiaryEntry) -> Void

    @State private var showPanel = false
    @State private var showSearch = false

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .sheet(isPresented: $showPanel) {
            NotebookPanel().environment(model)
        }
        .sheet(isPresented: $showSearch) {
            SearchScreen().environment(model)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Button {
                showPanel = true
            } label: {
                Image(systemName: "books.vertical")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(localized("notebooks.panel", "日记本列表"))

            Spacer(minLength: 0)

            VStack(spacing: 3) {
                Text(model.currentNotebook?.notebook.name ?? localized("notebook.default.name", "我的日记"))
                    .font(Theme.bodyMedium(18))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(Theme.ui(11))
                    .foregroundStyle(Theme.secondaryInk)
            }

            Spacer(minLength: 0)

            Button {
                showSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(localized("search.title", "搜索"))
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    private var subtitle: String {
        let count = model.entries.count
        let entries = count == 1
            ? localized("notebooks.oneEntry", "1 篇")
            : String(format: localized("notebooks.entries", "%d 篇"), count)
        if let updated = model.currentNotebook?.lastModified {
            return entries + " · " + DateText.relative(updated)
        }
        return entries
    }

    @ViewBuilder
    private var content: some View {
        if model.entries.isEmpty {
            ScrollView {
                EmptyStateView(
                    symbol: "square.and.pencil",
                    title: localized("notebooks.empty.title", "这一本还是空白"),
                    message: localized("notebooks.empty.message", "点下面的笔，写下第一篇。")
                )
                .frame(maxWidth: .infinity)
                .padding(.top, 96)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(model.entries) { entry in
                        EntryCardView(entry: entry, notebookName: notebookName(for: entry), tags: tags(for: entry))
                            .contentShape(Rectangle())
                            .onTapGesture { onEdit(entry) }
                            .contextMenu {
                                Button(role: .destructive) {
                                    model.deleteEntry(entry.id)
                                } label: {
                                    Label(localized("entry.delete", "删除"), systemImage: "trash")
                                }
                            }
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func notebookName(for entry: DiaryEntry) -> String {
        model.notebooks.first { $0.id == entry.notebookID }?.notebook.name
            ?? model.currentNotebook?.notebook.name
            ?? ""
    }

    private func tags(for entry: DiaryEntry) -> [Tag] {
        entry.tagIDs.compactMap { id in model.tags.first { $0.id == id } }
    }
}

struct EntryCardView: View {
    let entry: DiaryEntry
    let notebookName: String
    let tags: [Tag]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(DateText.card(entry.datedAt))
                    .font(Theme.ui(12, weight: .medium))
                    .foregroundStyle(Theme.secondaryInk)
                Text("·")
                    .foregroundStyle(Theme.secondaryInk.opacity(0.6))
                Text(notebookName)
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.secondaryInk.opacity(0.9))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            Text(EntryFormatting.excerpt(from: entry.body, limit: 180))
                .font(Theme.body(16))
                .lineSpacing(6)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(tags.prefix(3)) { tag in
                        TagChip(text: tag.name)
                    }
                }
            }
        }
        .padding(16)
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

enum DateText {
    static func card(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("MMMdEEE")
        return formatter.string(from: date)
    }

    static func full(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }

    static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = .current
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func daysLeft(deletedAt: Date, retention: Int = 30) -> Int {
        let elapsed = Int(Date().timeIntervalSince(deletedAt) / 86_400)
        return max(0, retention - elapsed)
    }
}
