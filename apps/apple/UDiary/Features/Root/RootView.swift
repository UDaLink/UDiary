import SwiftUI
import UDiaryDomain

enum RootTab: Hashable {
    case notebooks
    case management
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab: RootTab = .notebooks
    @State private var managementPath: [ManagementRoute] = []
    @State private var editingEntry: DiaryEntry?
    @State private var backgroundedAt: Date?
    @State private var lastAutoSync: Date?

    var body: some View {
        ZStack {
            PaperBackground()

            switch model.launchState {
            case .setup:
                OnboardingView()
            case .locked:
                UnlockView()
            case .ready:
                readyContent
            }

            if model.isAppLocked, model.launchState == .ready {
                LockOverlay()
                    .transition(.opacity)
            }
        }
        .fullScreenCover(item: $editingEntry) { entry in
            EditorScreen(entryID: entry.id)
                .environment(model)
        }
        .onChange(of: scenePhase) { _, phase in
            handleScenePhase(phase)
        }
        .task {
            guard model.launchState == .ready else { return }
            await autoSyncIfNeeded(force: true)
        }
    }

    private var readyContent: some View {
        Group {
            switch tab {
            case .notebooks:
                NotebooksScreen(
                    onCompose: openNewEntry,
                    onEdit: { editingEntry = $0 }
                )
            case .management:
                ManagementScreen(path: $managementPath)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if tab != .management || managementPath.isEmpty {
                UDiaryTabBar(selection: $tab, onCompose: openNewEntry)
            }
        }
    }

    private func openNewEntry() {
        guard model.launchState == .ready else { return }
        if let entry = model.createEntry() {
            editingEntry = entry
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            if model.settings.appLockEnabled {
                backgroundedAt = Date()
            }
            if model.settings.isSyncConfigured {
                Task { await model.syncNow() }
            }
        case .active:
            if let backgroundedAt, Date().timeIntervalSince(backgroundedAt) > 60 {
                model.lockUI()
            }
            backgroundedAt = nil
            Task { await autoSyncIfNeeded(force: false) }
        default:
            break
        }
    }

    private func autoSyncIfNeeded(force: Bool) async {
        guard model.launchState == .ready, model.settings.isSyncConfigured else { return }
        if !force, let lastAutoSync, Date().timeIntervalSince(lastAutoSync) < 60 { return }
        lastAutoSync = Date()
        await model.syncNow()
    }
}

struct UDiaryTabBar: View {
    @Binding var selection: RootTab
    var onCompose: () -> Void

    var body: some View {
        HStack(alignment: .center) {
            tabButton(.notebooks, icon: "book.closed", label: localized("tab.notebooks", "日记本"))
            Spacer(minLength: 0)
            composeButton
            Spacer(minLength: 0)
            tabButton(.management, icon: "slider.horizontal.3", label: localized("tab.management", "管理"))
        }
        .padding(.horizontal, 42)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.separator).frame(height: 0.5)
        }
    }

    private var composeButton: some View {
        Button(action: onCompose) {
            ZStack {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 54, height: 54)
                    .shadow(color: Theme.accent.opacity(0.25), radius: 10, y: 4)
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(Theme.paper)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(localized("tab.compose", "写日记"))
        .offset(y: -14)
    }

    private func tabButton(_ tab: RootTab, icon: String, label: String) -> some View {
        Button {
            selection = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .regular))
                Text(label)
                    .font(Theme.ui(10, weight: .medium))
            }
            .foregroundStyle(selection == tab ? Theme.accent : Theme.secondaryInk)
            .frame(width: 72)
        }
        .buttonStyle(.plain)
    }
}
