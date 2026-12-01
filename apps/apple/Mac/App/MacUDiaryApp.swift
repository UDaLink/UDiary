import AppKit
import SwiftUI

@MainActor
final class WindowCoordinator {
    static let shared = WindowCoordinator()
    var openMainWindow: (() -> Void)?
}

@MainActor
final class MacBoot {
    let model: MacAppModel?
    let error: String?

    init() {
        do {
            model = try MacAppModel()
            error = nil
        } catch {
            model = nil
            self.error = error.localizedDescription
        }
    }
}

@main
struct UDiaryMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    @State private var boot: MacBoot

    init() {
        _boot = State(initialValue: MacBoot())
    }

    var body: some Scene {
        Window(mLocalized("app.name", "予记"), id: "main") {
            MacBootstrapView(boot: boot)
                .frame(minWidth: 980, minHeight: 620)
                .tint(MacTheme.accent)
        }
        .defaultSize(width: 1200, height: 760)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands {
            MacCommands(boot: boot)
        }

        Settings {
            if let model = boot.model {
                MacSettingsView(model: model)
                    .tint(MacTheme.accent)
            } else {
                MacStartupErrorView(message: boot.error ?? "Unknown error")
                    .frame(width: 520, height: 320)
            }
        }
    }
}

struct MacBootstrapView: View {
    let boot: MacBoot

    var body: some View {
        if let model = boot.model {
            MacRootView(model: model)
                .background(OpenWindowRegistrar())
        } else {
            MacStartupErrorView(message: boot.error ?? "Unknown error")
        }
    }
}

struct MacStartupErrorView: View {
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.secondary)
            Text(mLocalized("bootstrap.failed", "无法打开日记库"))
                .font(.title3)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if let main = sender.windows.first(where: { $0.canBecomeMain }) {
                main.makeKeyAndOrderFront(nil)
            } else {
                WindowCoordinator.shared.openMainWindow?()
            }
        }
        return true
    }
}

private struct OpenWindowRegistrar: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                WindowCoordinator.shared.openMainWindow = {
                    openWindow(id: "main")
                }
            }
    }
}

struct MacCommands: Commands {
    let boot: MacBoot

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(mLocalized("mac.command.newEntry", "新建日记")) {
                boot.model?.createEntry()
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(boot.model?.launchState != .ready)

            Button(mLocalized("mac.command.newNotebook", "新建日记本")) {
                boot.model?.requestNewNotebook()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(boot.model?.launchState != .ready)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button(mLocalized("mac.command.search", "搜索全部日记")) {
                boot.model?.requestSearchFocus()
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(boot.model?.launchState != .ready)
        }

        CommandMenu(mLocalized("mac.command.menu", "日记")) {
            Button(mLocalized("sync.now", "立即同步")) {
                Task { await boot.model?.syncNow() }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(boot.model?.launchState != .ready || boot.model?.isSyncing == true)

            Button(mLocalized("mac.command.focus", "专注写作")) {
                boot.model?.isFocusMode.toggle()
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(boot.model?.launchState != .ready)

            Divider()

            Button(mLocalized("management.lockNow", "立即锁定日记库")) {
                boot.model?.lockVault()
            }
            .keyboardShortcut("l", modifiers: [.command, .control])
            .disabled(boot.model?.launchState != .ready)
        }

        CommandGroup(replacing: .help) {
            Link(
                mLocalized("mac.command.help", "予记帮助"),
                destination: URL(string: "https://github.com/UDaLink/UDiary")!
            )
        }
    }
}
