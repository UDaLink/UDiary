import SwiftUI
import UDiaryDomain

struct MacSidebarView: View {
    @Bindable var model: MacAppModel
    let onTrash: () -> Void
    let onNewNotebook: () -> Void

    @State private var showNewTag = false
    @State private var newTagName = ""
    @State private var renamingNotebook: NotebookID?
    @State private var notebookRenameText = ""
    @State private var deletingNotebook: NotebookID?
    @State private var renamingTag: TagID?
    @State private var tagRenameText = ""
    @State private var deletingTag: TagID?

    var body: some View {
        VStack(spacing: 0) {
            List(selection: selectionBinding) {
            Section {
                HStack(spacing: 7) {
                    Label(mLocalized("mac.sidebar.all", "所有日记"), systemImage: "tray.full")
                    Spacer(minLength: 4)
                }
                .tag(MacAppModel.SidebarSelection.all)
            }

            Section {
                ForEach(model.notebooks) { summary in
                    HStack(spacing: 7) {
                        Label(summary.notebook.name, systemImage: "book.closed")
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(summary.entryCount)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .tag(MacAppModel.SidebarSelection.notebook(summary.id))
                    .contextMenu {
                        Button {
                            renamingNotebook = summary.id
                            notebookRenameText = summary.notebook.name
                        } label: {
                            Label(mLocalized("notebook.rename", "重命名"), systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            deletingNotebook = summary.id
                        } label: {
                            Label(mLocalized("notebook.delete", "删除"), systemImage: "trash")
                        }
                    }
                }
            } header: {
                sectionHeader(mLocalized("notebooks.title", "日记本"), action: onNewNotebook, help: mLocalized("mac.sidebar.newNotebook", "新建日记本"))
            }

            Section {
                ForEach(model.tags) { tag in
                    Label(tag.name, systemImage: "number")
                        .tag(MacAppModel.SidebarSelection.tag(tag.id))
                        .contextMenu {
                            Button {
                                renamingTag = tag.id
                                tagRenameText = tag.name
                            } label: {
                                Label(mLocalized("tag.rename", "重命名标签"), systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                deletingTag = tag.id
                            } label: {
                                Label(mLocalized("tag.delete", "删除标签"), systemImage: "trash")
                            }
                        }
                }
            } header: {
                sectionHeader(mLocalized("mac.sidebar.tags", "标签"), action: {
                    newTagName = ""
                    showNewTag = true
                }, help: mLocalized("mac.sidebar.newTag", "新建标签"))
            }
            }
            .listStyle(.sidebar)
            Divider()
            bottomBar
        }
        .alert(mLocalized("mac.sidebar.newTag", "新建标签"), isPresented: $showNewTag) {
            TextField(mLocalized("tag.name", "标签名"), text: $newTagName)
            Button(mLocalized("common.create", "创建")) {
                let name = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { model.ensureTag(named: name) }
            }
            Button(mLocalized("common.cancel", "取消"), role: .cancel) {}
        }
        .alert(mLocalized("notebook.rename", "重命名"), isPresented: notebookRenameBinding) {
            TextField(mLocalized("notebook.name", "名称"), text: $notebookRenameText)
            Button(mLocalized("common.save", "保存")) {
                if let renamingNotebook {
                    model.renameNotebook(renamingNotebook, to: notebookRenameText)
                }
                renamingNotebook = nil
            }
            Button(mLocalized("common.cancel", "取消"), role: .cancel) { renamingNotebook = nil }
        }
        .alert(mLocalized("tag.rename", "重命名标签"), isPresented: tagRenameBinding) {
            TextField(mLocalized("tag.name", "标签名"), text: $tagRenameText)
            Button(mLocalized("common.save", "保存")) {
                if let renamingTag {
                    model.renameTag(renamingTag, to: tagRenameText)
                }
                renamingTag = nil
            }
            Button(mLocalized("common.cancel", "取消"), role: .cancel) { renamingTag = nil }
        }
        .confirmationDialog(
            mLocalized("notebook.delete.title", "删除这个日记本？"),
            isPresented: notebookDeleteBinding,
            titleVisibility: .visible
        ) {
            Button(mLocalized("notebook.delete.confirm", "删除并移到回收站"), role: .destructive) {
                if let deletingNotebook { model.deleteNotebook(deletingNotebook) }
                deletingNotebook = nil
            }
            Button(mLocalized("common.cancel", "取消"), role: .cancel) { deletingNotebook = nil }
        } message: {
            Text(mLocalized("notebook.delete.message", "本子里的日记会一起移到回收站，30 天内可以恢复。"))
        }
        .confirmationDialog(
            mLocalized("tag.delete.title", "删除这个标签？"),
            isPresented: tagDeleteBinding,
            titleVisibility: .visible
        ) {
            Button(mLocalized("tag.delete", "删除标签"), role: .destructive) {
                if let deletingTag { model.deleteTag(deletingTag) }
                deletingTag = nil
            }
            Button(mLocalized("common.cancel", "取消"), role: .cancel) { deletingTag = nil }
        } message: {
            Text(mLocalized("tag.delete.message", "标签会从所有日记上移除，日记本身不会删除。"))
        }
    }

    private var selectionBinding: Binding<MacAppModel.SidebarSelection?> {
        Binding(
            get: { Optional(model.sidebarSelection) },
            set: { value in
                if let value { model.selectSidebar(value) }
            }
        )
    }

    private func sectionHeader(_ title: String, action: @escaping () -> Void, help: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer()
            Button(action: action) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .help(help)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Button(action: onTrash) {
                    Label(mLocalized("management.trash", "最近删除"), systemImage: "trash")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 5)

                SettingsLink {
                    Label(mLocalized("mac.settings", "设置…"), systemImage: "gearshape")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 5)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .background(.bar)
    }

    private var notebookRenameBinding: Binding<Bool> {
        Binding(get: { renamingNotebook != nil }, set: { if !$0 { renamingNotebook = nil } })
    }

    private var notebookDeleteBinding: Binding<Bool> {
        Binding(get: { deletingNotebook != nil }, set: { if !$0 { deletingNotebook = nil } })
    }

    private var tagRenameBinding: Binding<Bool> {
        Binding(get: { renamingTag != nil }, set: { if !$0 { renamingTag = nil } })
    }

    private var tagDeleteBinding: Binding<Bool> {
        Binding(get: { deletingTag != nil }, set: { if !$0 { deletingTag = nil } })
    }
}

struct MacNewNotebookSheet: View {
    @Bindable var model: MacAppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(mLocalized("notebook.new", "新建日记本"))
                .font(.headline)
            TextField(mLocalized("notebook.name", "名称"), text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(create)
            HStack {
                Spacer()
                Button(mLocalized("common.cancel", "取消")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(mLocalized("common.create", "创建"), action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 360)
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model.createNotebook(named: trimmed)
        dismiss()
    }
}
