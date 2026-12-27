import AppKit
import SwiftUI

final class DevportAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        #if !DEBUG
        // Not for `swift run` or tests
        if Bundle.main.bundleURL.pathExtension == "app" { Task { await InstallCounter().countOnce() } }
        #endif
    }
}

@main
struct DevportApp: App {
    @NSApplicationDelegateAdaptor(DevportAppDelegate.self) private var appDelegate
    @State private var store = DevportStore()
    @State private var updater = AppUpdater()

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView(store: store, updater: updater)
        } label: {
            menuBarLabel
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarLabel: some View {
        Image(
            nsImage: MenuBarIconRenderer.render(
                portCount: store.menuBarPortCount,
                memText: store.menuBarMode == .compact ? store.menuBarMemoryText : "",
                waitingAgents: store.menuBarWaitingAgents,
                mode: store.menuBarMode
            )
        )
    }
}
