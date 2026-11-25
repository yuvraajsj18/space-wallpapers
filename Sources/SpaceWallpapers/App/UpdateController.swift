import Combine
import Foundation
import Observation
import Sparkle

@MainActor
@Observable
final class UpdateController {
    private var controller: SPUStandardUpdaterController?
    private var cancellable: AnyCancellable?

    private(set) var canCheckForUpdates = false
    let isSupported: Bool

    init() {
        // Sparkle requires a real .app bundle with Info.plist SUFeedURL; skip cleanly under `swift run`.
        let isBundledApp = Bundle.main.bundleURL.pathExtension == "app"
            && Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
        self.isSupported = isBundledApp

        guard isBundledApp else {
            return
        }

        let updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = updaterController
        self.canCheckForUpdates = updaterController.updater.canCheckForUpdates

        cancellable = updaterController.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.canCheckForUpdates = value
            }
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}
