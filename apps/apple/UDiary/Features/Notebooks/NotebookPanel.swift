import SwiftUI
import UDiaryDomain
import UDiaryStorage

struct NotebookPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var showCreate = false
    @State private var createName = ""
    @State private var renamingID: NotebookID?
    @State private var renameText = ""
    @State private var deletingID: NotebookID?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(model.notebooks) { summary in
                        row(summary)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                model.selectNotebook(summary.id)
                                dismiss()
                            }
                            .contextMenu {
                                Button {
                                    renamingID = summary.id
                                    renameText = summary.notebook.name
                                } label: {
                                    Label(localized("notebook.rename", "重命名"), systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    deletingID = summary.id
                                } label: {
                                    Label(localized("notebook.delete", "删除"), systemImage: "trash")
                                }
                            }
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.vertical, 12)
            }
            .background(Theme.paper)
            .navigationTitle(localized("notebooks.title", "日记本"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(localized("common.done", "完成")) { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        createName = ""
                        showCreate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .alert(localized("notebook.new", "新建日记本"), isPresented: $showCreate) {
            TextField(localized("notebook.name", "名称"), text: $createName)
            Button(localized("common.create", "创建")) {
                let name = createName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                model.createNotebook(named: name)
            }
            Button(localized("common.cancel", "取消"), role: .cancel) {}
        }
        .alert(localized("notebook.rename", "重命名"), isPresented: renameBinding) {
            TextField(localized("notebook.name", "名称"), text: $renameText)
            Button(localized("common.save", "保存")) {
                if let renamingID {
                    model.renameNotebook(renamingID, to: renameText)
                }
                renamingID = nil
            }
            Button(localized("common.cancel", "取消"), role: .cancel) {
                renamingID = nil
            }
        }
        .confirmationDialog(
            localized("notebook.delete.title", "删除这个日记本？"),
            isPresented: deleteBinding,
            titleVisibility: .visible
        ) {
            Button(localized("notebook.delete.confirm", "删除并移到回收站"), role: .destructive) {
                if let deletingID {
                    model.deleteNotebook(deletingID)
                }
                deletingID = nil
            }
            Button(localized("common.cancel", "取消"), role: .cancel) {
                deletingID = nil
            }
        } message: {
            Text(localized("notebook.delete.message", "本子里的日记会一起移到回收站，30 天内可以恢复。"))
        }
    }

    private func row(_ summary: NotebookSummary) -> some View {
        HStack(alignment: .center, spacing: 14) {
            RoundedRectangle(cornerRadius: 3)
                .fill(summary.id == model.currentNotebookID ? Theme.accent : Theme.separator)
                .frame(width: 4, height: 38)

            VStack(alignment: .leading, spacing: 5) {
                Text(summary.notebook.name)
                    .font(Theme.bodyMedium(17))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text("\(summary.entryCount) " + localized("notebook.entriesSuffix", "篇") + " · " + DateText.relative(summary.lastModified))
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.secondaryInk)
            }

            Spacer(minLength: 0)

            if summary.id == model.currentNotebookID {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.separator, lineWidth: 0.8)
        )
    }

    private var renameBinding: Binding<Bool> {
        Binding(
            get: { renamingID != nil },
            set: { if !$0 { renamingID = nil } }
        )
    }

    private var deleteBinding: Binding<Bool> {
        Binding(
            get: { deletingID != nil },
            set: { if !$0 { deletingID = nil } }
        )
    }
}
