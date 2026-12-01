import SwiftUI
import UDiaryDomain

struct SearchScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [DiaryEntry] = []
    @State private var editingEntry: DiaryEntry?
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.secondaryInk)
                    TextField(localized("search.placeholder", "搜索正文、标签、日记本"), text: $query)
                        .font(Theme.ui(16))
                        .focused($searchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Theme.secondaryInk.opacity(0.6))
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.separator, lineWidth: 0.8)
                )
                .padding(.horizontal, Theme.pagePadding)
                .padding(.vertical, 10)

                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    EmptyStateView(
                        symbol: "text.magnifyingglass",
                        title: localized("search.hint.title", "找一句话"),
                        message: localized("search.hint.message", "输入几个字，正文、标签和日记本名都会一起找。")
                    )
                    .frame(maxHeight: .infinity)
                } else if results.isEmpty {
                    EmptyStateView(
                        symbol: "magnifyingglass",
                        title: localized("search.empty.title", "没有找到"),
                        message: localized("search.empty.message", "换个词试试。")
                    )
                    .frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(results) { entry in
                                EntryCardView(
                                    entry: entry,
                                    notebookName: notebookName(for: entry),
                                    tags: tags(for: entry)
                                )
                                .contentShape(Rectangle())
                                .onTapGesture { editingEntry = entry }
                            }
                        }
                        .padding(.horizontal, Theme.pagePadding)
                        .padding(.bottom, 24)
                    }
                }
            }
            .background(Theme.paper)
            .navigationTitle(localized("search.title", "搜索"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(localized("common.done", "完成")) { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
            }
            .fullScreenCover(item: $editingEntry) { entry in
                EditorScreen(entryID: entry.id).environment(model)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                searchFocused = true
            }
        }
        .onChange(of: query) { _, value in
            searchTask?.cancel()
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                results = []
                return
            }
            searchTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled else { return }
                results = (try? model.store.search(trimmed)) ?? []
            }
        }
    }

    private func notebookName(for entry: DiaryEntry) -> String {
        model.notebooks.first { $0.id == entry.notebookID }?.notebook.name ?? ""
    }

    private func tags(for entry: DiaryEntry) -> [Tag] {
        entry.tagIDs.compactMap { id in model.tags.first { $0.id == id } }
    }
}
