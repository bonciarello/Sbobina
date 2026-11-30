import AppKit
import SbobinaKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel!
    private var updater: Updater!
    private var statusItem: StatusItemController!
    private let notifier = Notifier()

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Qui e non in `didFinishLaunching`: i file aperti con "Apri con"
        // arrivano prima che il lancio sia concluso.
        NSApp.mainMenu = MainMenu.make()

        model = AppModel.live()
        updater = Updater.live()
        statusItem = StatusItemController(model: model, updater: updater)

        model.onJobFinished = { [weak self] job in
            guard let self, !self.statusItem.isPopoverShown else { return }
            self.notifier.jobFinished(job)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        enableLaunchAtLoginOnFirstRun()
        showSettingsOnFirstRun()
        updater.startAutomaticChecks()
    }

    /// Riaprire l'app mentre è già attiva (da Spotlight o dal Finder) mostra il popover.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusItem.showPopover()
        return false
    }

    /// File trascinati sull'icona dell'app nel Finder o aperti con "Apri con".
    func application(_ application: NSApplication, open urls: [URL]) {
        model.enqueue(urls)
        DispatchQueue.main.async { [statusItem] in
            statusItem?.showPopover()
        }
    }

    // MARK: Primo avvio

    /// Appena installata in Applicazioni l'app si registra per partire al login.
    /// Succede una volta sola: poi decide l'interruttore nelle impostazioni.
    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didSetUpLoginItem"
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: key) else { return }

        let path = Bundle.main.bundlePath
        let isInstalled = path.hasPrefix("/Applications/")
            || path.hasPrefix(NSHomeDirectory() + "/Applications/")
        guard isInstalled else { return }

        defaults.set(true, forKey: key)
        model.setLaunchAtLogin(true)
    }

    private func showSettingsOnFirstRun() {
        let key = "didShowWelcome"
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: key), !model.isReady else { return }

        defaults.set(true, forKey: key)
        model.screen = .settings
        statusItem.showPopover()
    }
}
