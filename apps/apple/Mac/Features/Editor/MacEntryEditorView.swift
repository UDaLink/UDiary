import SwiftUI
import UDiaryDomain

struct MacEntryEditorView: View {
    @Bindable var model: MacAppModel
    let entryID: EntryID

    @State private var text = ""
    @State private var datedAt = Date()
    @State private var notebookID: NotebookID?
    @State private var selectedTagIDs: Set<TagID> = []
    @State private var loaded = false
    @State private var ready = false
    @State private var saveState: SaveState = .saved
    @State private var saveTask: Task<Void, Never>?

    @State private var showDatePicker = false
    @State private var showTagPicker = false
    @State private var showDeleteConfirm = false

    private enum SaveState {
        case saved
        case saving
    }

    var body: some View {
        VStack(spacing: 0) {
            metaBar
            Divider()
            editor
            Divider()
            statusBar
        }
        .background(MacTheme.editorBackground)
        .task(id: entryID) { load() }
        .onChange(of: text) { _, value in
            guard ready else { return }
            scheduleSave(value)
        }
        .onChange(of: datedAt) { _, _ in
            guard ready else { return }
            persist()
        }
        .onChange(of: notebookID) { _, _ in
            guard ready else { return }
            persist()
        }
        .onChange(of: selectedTagIDs) { _, _ in
            guard ready else { return }
            persist()
        }
        .onChange(of: model.isAppLocked) { _, locked in
            if locked { persistIfPossible() }
        }
        .onDisappear {
            saveTask?.cancel()
            if loaded {
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   model.entry(entryID)?.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                    model.clearDraft(entryID)
                    model.discardEmptyEntry(entryID)
                } else {
                    persist()
                }
            }
        }
        .confirmationDialog(
            mLocalized("editor.delete.title", "删除这篇日记？"),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(mLocalized("editor.delete.confirm", "移到回收站"), role: .destructive) {
                model.deleteEntry(entryID)
            }
            Button(mLocalized("common.cancel", "取消"), role: .cancel) {}
        }
    }

    // MARK: - Chrome

    private var metaBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(model.notebooks) { summary in
                        Button {
                            notebookID = summary.id
                        } label: {
                            if summary.id == notebookID {
                                Label(summary.notebook.name, systemImage: "checkmark")
                            } else {
                                Text(summary.notebook.name)
                            }
                        }
                    }
                } label: {
                    Label(notebookName, systemImage: "book.closed")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button {
                    showDatePicker = true
                } label: {
                    Label(MacDateText.day(datedAt), systemImage: "calendar")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showDatePicker, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(mLocalized("editor.changeDate", "修改日期"))
                            .font(.headline)
                        DatePicker(
                            "",
                            selection: $datedAt,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .labelsHidden()
                        .datePickerStyle(.field)
                        HStack {
                            Spacer()
                            Button(mLocalized("common.done", "完成")) { showDatePicker = false }
                                .keyboardShortcut(.defaultAction)
                        }
                    }
                    .padding(16)
                    .frame(width: 280)
                }

                Spacer(minLength: 0)

                Button {
                    showTagPicker = true
                } label: {
                    Label(mLocalized("editor.tags", "标签"), systemImage: "number")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showTagPicker, arrowEdge: .bottom) {
                    MacTagPicker(model: model, selected: $selectedTagIDs)
                }

                Menu {
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label(mLocalized("entry.delete", "删除"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if !selectedTagIDs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(selectedTagIDs), id: \.self) { id in
                            if let tag = model.tags.first(where: { $0.id == id }) {
                                Button {
                                    selectedTagIDs.remove(id)
                                } label: {
                                    Text("#\(tag.name)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(MacTheme.accent)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(MacTheme.accent.opacity(0.10), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .help(mLocalized("mac.tag.remove", "移除标签"))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 6)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(mLocalized("editor.placeholder", "写点什么…"))
                    .font(.system(size: MacTheme.editorFontSize))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 20)
                    .padding(.top, 22)
                    .allowsHitTesting(false)
            }

            MacTextEditor(text: $text, autoFocus: !model.isSearchActive)
                .padding(.horizontal, 20)
                .padding(.vertical, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(MacTheme.editorBackground)
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text(wordCountText)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(saveState == .saved ? MacTheme.accent.opacity(0.8) : Color.secondary.opacity(0.45))
                    .frame(width: 5, height: 5)
                Text(saveState == .saved
                     ? mLocalized("editor.saved", "已保存")
                     : mLocalized("editor.saving", "保存中…"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Data

    private var notebookName: String {
        guard let notebookID else { return "" }
        return model.notebooks.first { $0.id == notebookID }?.notebook.name ?? ""
    }

    private var wordCountText: String {
        String(format: mLocalized("editor.wordCount", "%d 字"), WordCount.count(text))
    }

    private func load() {
        guard let entry = model.entry(entryID) else { return }
        loaded = false
        ready = false
        text = model.draft(for: entryID) ?? entry.body
        datedAt = entry.datedAt
        notebookID = entry.notebookID
        selectedTagIDs = Set(entry.tagIDs)
        loaded = true
        saveState = .saved
        DispatchQueue.main.async {
            ready = true
        }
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

    private func persistIfPossible() {
        guard loaded else { return }
        persist()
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
}

struct MacTagPicker: View {
    @Bindable var model: MacAppModel
    @Binding var selected: Set<TagID>

    @Environment(\.dismiss) private var dismiss
    @State private var newTag = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(mLocalized("editor.tags", "标签"))
                .font(.headline)

            HStack(spacing: 6) {
                TextField(mLocalized("editor.newTag", "新建标签"), text: $newTag)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addTag)
                Button(mLocalized("common.add", "添加"), action: addTag)
                    .disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Divider()

            if model.tags.isEmpty {
                Text(mLocalized("editor.noTags", "还没有标签。"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(model.tags) { tag in
                            Button {
                                toggle(tag.id)
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: selected.contains(tag.id) ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(selected.contains(tag.id) ? MacTheme.accent : Color.secondary)
                                    Text(tag.name)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                                .padding(.vertical, 3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 210)
            }

            HStack {
                Spacer()
                Button(mLocalized("common.done", "完成")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 280)
    }

    private func addTag() {
        let name = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let tag = model.ensureTag(named: name) else { return }
        selected.insert(tag.id)
        newTag = ""
    }

    private func toggle(_ id: TagID) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }
}
