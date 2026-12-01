import SwiftUI
import UDiaryDomain

struct EditorScreen: View {
    let entryID: EntryID

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var datedAt = Date()
    @State private var notebookID: NotebookID?
    @State private var selectedTagIDs: Set<TagID> = []
    @State private var loaded = false
    @State private var saveState: SaveState = .saved
    @State private var saveTask: Task<Void, Never>?

    @State private var showDatePicker = false
    @State private var showNotebookPicker = false
    @State private var showTagPicker = false
    @State private var showDeleteConfirm = false

    @FocusState private var focused: Bool

    private enum SaveState {
        case saved
        case saving
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            metaRow
            if !selectedTagIDs.isEmpty {
                selectedTagsRow
            }
            editor
            bottomBar
        }
        .background(Theme.paper)
        .task {
            loadIfNeeded()
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                focused = true
            }
        }
        .onChange(of: text) { _, newValue in
            guard loaded else { return }
            scheduleSave(newValue)
        }
        .onDisappear {
            saveTask?.cancel()
            if loaded {
                persist()
            }
        }
        .sheet(isPresented: $showDatePicker) {
            DatePickerSheet(date: $datedAt) {
                persist()
            }
            .environment(model)
        }
        .sheet(isPresented: $showNotebookPicker) {
            NotebookPickerSheet(selected: $notebookID) {
                persist()
            }
            .environment(model)
        }
        .sheet(isPresented: $showTagPicker) {
            TagPickerSheet(selected: $selectedTagIDs) {
                persist()
            }
            .environment(model)
        }
        .confirmationDialog(
            localized("editor.delete.title", "删除这篇日记？"),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(localized("editor.delete.confirm", "移到回收站"), role: .destructive) {
                model.deleteEntry(entryID)
                dismiss()
            }
            Button(localized("common.cancel", "取消"), role: .cancel) {}
        }
    }

    // MARK: - Chrome

    private var topBar: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(localized("common.close", "关闭"))

            Spacer()

            Text(DateText.day(datedAt))
                .font(Theme.ui(12, weight: .medium))
                .foregroundStyle(Theme.secondaryInk)

            Spacer()

            Menu {
                Button {
                    showDatePicker = true
                } label: {
                    Label(localized("editor.changeDate", "修改日期"), systemImage: "calendar")
                }
                Button {
                    showNotebookPicker = true
                } label: {
                    Label(localized("editor.moveNotebook", "移动到日记本"), systemImage: "book.closed")
                }
                Divider()
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label(localized("entry.delete", "删除"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 6)
    }

    private var metaRow: some View {
        HStack(spacing: 8) {
            Button {
                showNotebookPicker = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 11))
                    Text(notebookName)
                        .font(Theme.ui(12, weight: .medium))
                }
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.accent.opacity(0.1)))
            }
            .buttonStyle(.plain)

            Button {
                showTagPicker = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "number")
                        .font(.system(size: 11))
                    Text(localized("editor.tags", "标签"))
                        .font(Theme.ui(12, weight: .medium))
                }
                .foregroundStyle(Theme.secondaryInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().stroke(Theme.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Spacer()
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.bottom, 6)
    }

    private var selectedTagsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(selectedTagIDs), id: \.self) { id in
                    if let tag = model.tags.first(where: { $0.id == id }) {
                        Button {
                            selectedTagIDs.remove(id)
                            persist()
                        } label: {
                            TagChip(text: tag.name, selected: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, Theme.pagePadding)
        }
        .padding(.bottom, 4)
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(localized("editor.placeholder", "写点什么…"))
                    .font(Theme.body(18))
                    .foregroundStyle(Theme.secondaryInk.opacity(0.55))
                    .padding(.horizontal, 21)
                    .padding(.top, 12)
                    .allowsHitTesting(false)
            }

            TextEditor(text: $text)
                .font(Theme.body(18))
                .lineSpacing(9)
                .foregroundStyle(Theme.ink)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .focused($focused)
        }
        .frame(maxHeight: .infinity)
    }

    private var bottomBar: some View {
        HStack {
            Text(wordCountText)
                .font(Theme.ui(11))
                .foregroundStyle(Theme.secondaryInk)

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(saveState == .saved ? Theme.accent.opacity(0.7) : Theme.secondaryInk.opacity(0.5))
                    .frame(width: 5, height: 5)
                Text(saveState == .saved
                     ? localized("editor.saved", "已保存")
                     : localized("editor.saving", "保存中…"))
                    .font(Theme.ui(11))
                    .foregroundStyle(Theme.secondaryInk)
            }
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(Theme.paper)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.separator).frame(height: 0.5)
        }
    }

    // MARK: - Data

    private var notebookName: String {
        guard let notebookID else { return "" }
        return model.notebooks.first { $0.id == notebookID }?.notebook.name ?? ""
    }

    private var wordCountText: String {
        let count = WordCount.count(text)
        return String(format: localized("editor.wordCount", "%d 字"), count)
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        if let entry = try? model.store.entry(entryID) {
            text = model.draft(for: entryID) ?? entry.body
            datedAt = entry.datedAt
            notebookID = entry.notebookID
            selectedTagIDs = Set(entry.tagIDs)
        }
        loaded = true
    }

    private func scheduleSave(_ value: String) {
        saveState = .saving
        model.saveDraft(entryID, body: value)

        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            persist()
        }
    }

    private func persist() {
        guard loaded, let notebookID else { return }
        model.saveEntry(
            entryID,
            body: text,
            notebookID: notebookID,
            datedAt: datedAt,
            tagIDs: Array(selectedTagIDs)
        )
        model.clearDraft(entryID)
        saveState = .saved
    }

    private func close() {
        saveTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            model.discardEmptyEntry(entryID)
        } else {
            persist()
        }
        loaded = false
        dismiss()
    }
}

// MARK: - Pickers

struct DatePickerSheet: View {
    @Binding var date: Date
    var onChange: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack {
                DatePicker(
                    "",
                    selection: $date,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.graphical)
                .tint(Theme.accent)
                .padding()
                Spacer()
            }
            .background(Theme.paper)
            .navigationTitle(localized("editor.changeDate", "修改日期"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(localized("common.done", "完成")) {
                        onChange()
                        dismiss()
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct NotebookPickerSheet: View {
    @Binding var selected: NotebookID?
    var onChange: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(model.notebooks) { summary in
                        Button {
                            selected = summary.id
                            onChange()
                            dismiss()
                        } label: {
                            HStack {
                                Text(summary.notebook.name)
                                    .font(Theme.body(16))
                                    .foregroundStyle(Theme.ink)
                                Spacer()
                                if summary.id == selected {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.card)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.paper)
            .navigationTitle(localized("editor.moveNotebook", "移动到日记本"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}

struct TagPickerSheet: View {
    @Binding var selected: Set<TagID>
    var onChange: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var newTag = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        TextField(localized("editor.newTag", "新建标签"), text: $newTag)
                            .font(Theme.ui(15))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(Theme.card)
                            )
                            .onSubmit(addTag)

                        Button(localized("common.add", "添加"), action: addTag)
                            .font(Theme.ui(14, weight: .medium))
                            .foregroundStyle(Theme.accent)
                            .disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if model.tags.isEmpty {
                        Text(localized("editor.noTags", "还没有标签。"))
                            .font(Theme.ui(13))
                            .foregroundStyle(Theme.secondaryInk)
                    } else {
                        FlowLayout(spacing: 8) {
                            ForEach(model.tags) { tag in
                                Button {
                                    toggle(tag.id)
                                } label: {
                                    TagChip(text: tag.name, selected: selected.contains(tag.id))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(Theme.pagePadding)
            }
            .background(Theme.paper)
            .navigationTitle(localized("editor.tags", "标签"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(localized("common.done", "完成")) {
                        onChange()
                        dismiss()
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func addTag() {
        let name = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let tag = model.ensureTag(name) else { return }
        selected.insert(tag.id)
        newTag = ""
        onChange()
    }

    private func toggle(_ id: TagID) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
        onChange()
    }
}

/// Minimal wrapping layout so tag chips flow onto multiple lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            totalWidth = max(totalWidth, x - spacing)
        }
        return CGSize(width: totalWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
