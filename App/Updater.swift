import Sparkle

/// Sparkle 2 (docs/release.md): reads the appcast at each launch and once a day while automatic checks are on, and on
/// "Check for Updates…". Started at launch so a check that comes due starts on time; it does no other work at idle.
@MainActor
final class Updater: NSObject {
    /// The updater for the release install. A development build (`make build`, `Install`) gets none: it is never
    /// offered a release, and the menu item and the Updates section hide.
    static func forThisBuild() -> Updater? {
        Install.isRelease ? Updater() : nil
    }

    /// A launch or daily check found an update. Sparkle brings its alert to the front when the feed answers within 3 s
    /// of launch; later it waits until kotoba is active (in the Dock) or opens it behind other windows (menu bar only).
    /// Until the user looks at the alert, the menu bar icon shows a dot and the menu offers "Install Update…".
    private(set) var hasWaitingUpdate = false {
        didSet {
            if hasWaitingUpdate != oldValue { onWaitingUpdateChange?() }
        }
    }

    var onWaitingUpdateChange: (@MainActor () -> Void)?

    /// Lazy only because it needs `self` as its delegate; `init` builds it, which starts the updater.
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)

    private override init() {
        super.init()
        // Sparkle supports this call only right after the updater starts and only while automatic checks are on.
        if checksAutomatically {
            controller.updater.checkForUpdatesInBackground()
        }
    }

    /// False while Sparkle reads the feed or downloads an update in the background; the menu item is disabled then.
    var canCheck: Bool { controller.updater.canCheckForUpdates }

    var checksAutomatically: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    /// Starts a check, or brings an update that is already shown to the front. Sparkle activates kotoba itself.
    func check() {
        controller.checkForUpdates(nil)
    }
}

// Sparkle calls these on the main thread.
extension Updater: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if !state.userInitiated {
            hasWaitingUpdate = true
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        hasWaitingUpdate = false
    }

    func standardUserDriverWillFinishUpdateSession() {
        hasWaitingUpdate = false
    }
}
