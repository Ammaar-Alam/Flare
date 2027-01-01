import Sparkle

/// Checks for new versions with Sparkle's own window
@MainActor
final class Updates: NSObject, SPUUpdaterDelegate {
    var includesBetas = false
    private var controller: SPUStandardUpdaterController?

    /// Only the app bundle knows where to look
    func start() {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    @objc func check() {
        controller?.checkForUpdates(nil)
    }

    nonisolated func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        MainActor.assumeIsolated { includesBetas ? ["beta"] : [] }
    }
}
