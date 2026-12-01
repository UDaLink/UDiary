import AppKit
import SwiftUI

struct MacRootView: View {
    @Bindable var model: MacAppModel

    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showTrash = false
    @State private var showConflicts = false
    @State private var showNewNotebook = false
    @State private var showRestoreBackup = false

    var body: some View {
        ZStack {
            switch model.launchState {
            case .setup:
                MacOnboardingView(model: model, showRestoreBackup: $showRestoreBackup)
            case .locked:
                MacUnlockView(model: model)
            case .ready:
                MacMainView(model: model, columnVisibility: $columnVisibility, showTrash: $showTrash, showConflicts: $showConflicts)
            }

            if model.isAppLocked, model.launchState == .ready {
                MacLockOverlay(model: model)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: model.isAppLocked)
        .background(WindowIdentifierSetter(identifier: "main").allowsHitTesting(false))
        .sheet(isPresented: $showTrash) {
            MacTrashView(model: model)
                .frame(minWidth: 620, minHeight: 480)
        }
        .sheet(isPresented: $showConflicts) {
            MacConflictSheet(model: model)
        }
        .sheet(isPresented: $showNewNotebook) {
            MacNewNotebookSheet(model: model)
        }
        .sheet(isPresented: $showRestoreBackup) {
            MacRestoreBackupSheet(model: model, isPresented: $showRestoreBackup)
        }
        .onChange(of: model.newNotebookRequest) { _, _ in
            showNewNotebook = true
        }
        .onChange(of: model.isFocusMode) { _, focused in
            columnVisibility = focused ? .detailOnly : .all
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard model.launchState == .ready else { return }
            Task { await model.autoSyncIfNeeded(force: false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            guard let window = notification.object as? NSWindow,
                  window.identifier?.rawValue == "main" else { return }
            model.lockUI()
        }
        .task {
            guard model.launchState == .ready else { return }
            await model.autoSyncIfNeeded(force: true)
        }
    }
}

/// SwiftUI's `Window(id:)` does not expose its identifier on the AppKit window,
/// so window-scoped behaviour (lock on close, Cmd-F search) needs it set explicitly.
private struct WindowIdentifierSetter: NSViewRepresentable {
    let identifier: String

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            view.window?.identifier = NSUserInterfaceItemIdentifier(identifier)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            guard nsView.window?.identifier?.rawValue != identifier else { return }
            nsView.window?.identifier = NSUserInterfaceItemIdentifier(identifier)
        }
    }
}

struct MacMainView: View {
    @Bindable var model: MacAppModel
    @Binding var columnVisibility: NavigationSplitViewVisibility
    @Binding var showTrash: Bool
    @Binding var showConflicts: Bool

    @State private var isSyncing = false

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            MacSidebarView(
                model: model,
                onTrash: { showTrash = true },
                onNewNotebook: { model.requestNewNotebook() }
            )
            .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        } content: {
            MacEntryListPane(model: model)
                .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 480)
        } detail: {
            MacDetailPane(model: model)
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: model.isSyncing, initial: true) { _, value in
            isSyncing = value
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                MacSearchField(model: model)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if !model.openConflicts.isEmpty {
                    Button {
                        showConflicts = true
                    } label: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .help(mLocalized("conflict.toolbar", "有同步冲突待处理"))
                }

                Button {
                    Task { await model.syncNow() }
                } label: {
                    if isSyncing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
                .help(mLocalized("sync.now", "立即同步"))
                .accessibilityLabel(isSyncing ? mLocalized("sync.running", "正在同步") : mLocalized("sync.now", "立即同步"))
                .accessibilityIdentifier("mac.sync")
                .disabled(isSyncing || !model.settings.isSyncConfigured)

                Button {
                    model.createEntry()
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .help(mLocalized("mac.command.newEntry", "新建日记"))
                .disabled(!model.canCreateEntry)
            }

            ToolbarItem(placement: .automatic) {
                Menu {
                    Button {
                        model.isFocusMode.toggle()
                    } label: {
                        Label(mLocalized("mac.command.focus", "专注写作"), systemImage: "rectangle.expand.vertical")
                    }

                    Button {
                        showTrash = true
                    } label: {
                        Label(mLocalized("management.trash", "最近删除"), systemImage: "trash")
                    }

                    Button {
                        showConflicts = true
                    } label: {
                        Label(
                            model.openConflicts.isEmpty
                                ? mLocalized("conflict.menu", "同步冲突")
                                : String(format: mLocalized("conflict.menu.count", "同步冲突（%d）"), model.openConflicts.count),
                            systemImage: "exclamationmark.triangle"
                        )
                    }
                    .disabled(model.openConflicts.isEmpty)

                    Divider()

                    SettingsLink {
                        Label(mLocalized("mac.settings", "设置…"), systemImage: "gearshape")
                    }

                    Button {
                        model.lockVault()
                    } label: {
                        Label(mLocalized("management.lockNow", "立即锁定日记库"), systemImage: "lock")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .help(mLocalized("mac.toolbar.more", "更多"))
            }
        }
        .overlay(alignment: .top) {
            if model.isFocusMode {
                HStack {
                    Spacer()
                    Button {
                        model.isFocusMode = false
                        columnVisibility = .all
                    } label: {
                        Label(mLocalized("mac.focus.exit", "退出专注模式"), systemImage: "xmark")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
                .padding(.top, 2)
            }
        }
    }
}

struct MacSearchField: View {
    @Bindable var model: MacAppModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            TextField(mLocalized("search.placeholder", "搜索正文、标签、日记本"), text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
                .accessibilityIdentifier("mac.search")
                .onSubmit {
                    model.refreshSearchResults()
                }

            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(mLocalized("mac.search.clear", "清除搜索"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(width: 260)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onChange(of: model.searchFocusRequest) { _, _ in
            focusSearchField()
        }
        .onExitCommand {
            if !model.searchText.isEmpty {
                model.searchText = ""
            }
        }
    }

    private var placeholder: String {
        mLocalized("search.placeholder", "搜索正文、标签、日记本")
    }

    /// SwiftUI's FocusState does not reliably move focus into a toolbar field, so
    /// fall back to the AppKit text field that backs this toolbar item.
    private func focusSearchField() {
        DispatchQueue.main.async {
            focused = true
            guard let window = NSApp.keyWindow ?? NSApp.mainWindow,
                  let field = Self.findTextField(in: window.contentView?.superview,
                                                 placeholder: placeholder) else { return }
            window.makeFirstResponder(field)
            field.selectText(nil)
        }
    }

    private static func findTextField(in view: NSView?, placeholder: String) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.placeholderString == placeholder {
            return field
        }
        for subview in view.subviews {
            if let found = findTextField(in: subview, placeholder: placeholder) {
                return found
            }
        }
        return nil
    }
}

struct MacDetailPane: View {
    @Bindable var model: MacAppModel

    var body: some View {
        if let entryID = model.selectedEntryID {
            MacEntryEditorView(model: model, entryID: entryID)
                .id(entryID)
        } else {
            ContentUnavailableView(
                mLocalized("mac.detail.empty.title", "选择一篇日记"),
                systemImage: "book.closed",
                description: Text(mLocalized("mac.detail.empty.message", "从中间列表选一篇，或按 ⌘N 新建。"))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
