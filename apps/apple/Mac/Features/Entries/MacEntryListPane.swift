import SwiftUI
import UDiaryDomain

struct MacEntryListPane: View {
    @Bindable var model: MacAppModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(model.isSearchActive ? mLocalized("search.title", "搜索") : model.selectionTitle)
                .font(.headline)
                .lineLimit(1)

            Text("\(model.entries.count) " + mLocalized("mac.entries.count", "篇"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            if model.isSearchActive {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(mLocalized("mac.search.clear", "清除搜索"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if model.entries.isEmpty {
            if model.isSearchActive {
                ContentUnavailableView(
                    mLocalized("search.empty.title", "没有找到"),
                    systemImage: "magnifyingglass",
                    description: Text(mLocalized("search.empty.message", "换个词试试。"))
                )
                .frame(maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label(mLocalized("notebooks.empty.title", "这一本还是空白"), systemImage: "square.and.pencil")
                } description: {
                    Text(mLocalized("notebooks.empty.message", "写下第一篇。"))
                } actions: {
                    Button(mLocalized("mac.command.newEntry", "新建日记")) {
                        model.createEntry()
                    }
                    .disabled(!model.canCreateEntry)
                }
                .frame(maxHeight: .infinity)
            }
        } else {
            List(selection: $model.selectedEntryID) {
                ForEach(model.entries) { entry in
                    MacEntryRow(
                        entry: entry,
                        notebookName: notebookName(for: entry),
                        tags: tags(for: entry),
                        showsNotebook: showsNotebook
                    )
                    .tag(entry.id)
                    .accessibilityIdentifier("entry-\(entry.id.description)")
                    .contextMenu {
                        Button(role: .destructive) {
                            model.deleteEntry(entry.id)
                        } label: {
                            Label(mLocalized("entry.delete", "删除"), systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.inset)
            .accessibilityIdentifier("mac.entryList")
        }
    }

    private var showsNotebook: Bool {
        if model.isSearchActive { return true }
        if case .notebook = model.sidebarSelection { return false }
        return true
    }

    private func notebookName(for entry: DiaryEntry) -> String {
        model.notebooks.first { $0.id == entry.notebookID }?.notebook.name ?? ""
    }

    private func tags(for entry: DiaryEntry) -> [Tag] {
        entry.tagIDs.compactMap { id in model.tags.first { $0.id == id } }
    }
}

struct MacEntryRow: View {
    let entry: DiaryEntry
    let notebookName: String
    let tags: [Tag]
    let showsNotebook: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(MacDateText.list(entry.datedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if showsNotebook, !notebookName.isEmpty {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Text(notebookName)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Text(entry.body.isEmpty ? mLocalized("mac.entry.blank", "空白日记") : EntryFormatting.excerpt(from: entry.body, limit: 160))
                .font(.system(size: 13))
                .foregroundStyle(entry.body.isEmpty ? .secondary : .primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            if !tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(tags.prefix(3)) { tag in
                        Text("#\(tag.name)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 5)
        // `List` can propose a too-short height to the first row when the
        // content column is hosted in a `NavigationSplitView`, clipping the
        // second excerpt line. Keep a floor that fits date + two lines of body
        // (and an extra tag line when tags are present).
        .frame(maxWidth: .infinity, minHeight: tags.isEmpty ? 72 : 88, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}
