import AppKit
import Observation
import Sparkle

@Observable
@MainActor
final class AppUpdater: NSObject {
    /// Set when a background check found an update the user hasn't looked at yet
    private(set) var availableVersion: String?

    /// nil outside an app bundle (`swift run`, tests), where there is no feed or signature to check
    @ObservationIgnored private var controller: SPUStandardUpdaterController?

    override init() {
        super.init()
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
    }

    var isAvailable: Bool { controller != nil }

    /// Also opens the update already found by a background check
    func checkForUpdates() {
        // A menu bar app isn't frontmost, so the update window would open behind everything
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }
}

/// Background checks show a button in the popover instead of opening a window nobody would notice
extension AppUpdater: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate { availableVersion = update.displayVersionString }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        availableVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
    }
}
