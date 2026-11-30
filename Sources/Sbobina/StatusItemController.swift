import AppKit
import SbobinaKit
import SwiftUI

/// Icona nella barra dei menu e popover che si apre sotto di essa.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate, NSWindowDelegate {
    private let model: AppModel
    private let updater: Updater
    private let statusItem: NSStatusItem
    private let popover = NSPopover()

    private var outsideClickMonitor: Any?
    private var escapeMonitor: Any?
    private var appearanceObservation: NSKeyValueObservation?
    /// Punto in cui è iniziato l'ultimo clic fuori dal popover.
    private var pressLocation: NSPoint?
    private var placementRetries = 0

    var isPopoverShown: Bool { popover.isShown }

    init(model: AppModel, updater: Updater) {
        self.model = model
        self.updater = updater
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        configureButton()
        configurePopover()
        trackActivity()
    }

    // MARK: Icona

    private func configureButton() {
        statusItem.autosaveName = "Sbobina"
        guard let button = statusItem.button else { return }

        let icon = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Sbobina")
        icon?.isTemplate = true
        button.image = icon
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        button.target = self
        button.action = #selector(statusButtonClicked)
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])

        // Trascinare un file sull'icona apre il popover; rilasciarlo lì lo trascrive.
        button.window?.registerForDraggedTypes([.fileURL])
        button.window?.delegate = self
    }

    @objc private func statusButtonClicked() {
        let event = NSApp.currentEvent
        let isSecondaryClick = event?.type == .rightMouseDown
            || event?.modifierFlags.contains(.control) == true
        if isSecondaryClick {
            showMenu()
        } else if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    /// Mentre un file è in lavorazione, accanto all'icona compare l'avanzamento.
    private func trackActivity() {
        withObservationTracking {
            let title = switch model.activity {
            case .idle: ""
            case .progress(let fraction): " \(Int(fraction * 100))%"
            case .working: " …"
            }
            statusItem.button?.title = title
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackActivity() }
        }
    }

    // MARK: Menu del clic destro

    private func showMenu() {
        closePopover()

        let menu = NSMenu()
        menu.addItem(item("Apri cartella Trascrizioni", #selector(openTranscriptsFolder)))
        menu.addItem(item("Impostazioni…", #selector(openSettings)))
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Esci da Sbobina",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        // Assegnare il menu solo per la durata del clic lascia al clic sinistro il popover.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openTranscriptsFolder() {
        model.openTranscriptsFolder()
    }

    @objc private func openSettings() {
        model.screen = .settings
        showPopover()
    }

    // MARK: Popover

    private func configurePopover() {
        let host = NSHostingController(rootView: PopoverView(model: model, updater: updater))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        // La chiusura è gestita qui sotto: con `.transient` il popover sparirebbe
        // appena si tocca il Finder per prendere il file da trascinare.
        popover.behavior = .applicationDefined
        popover.delegate = self

        // Il popover segue il tema chiaro o scuro del sistema, anche se cambia mentre è aperto.
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.syncAppearance() }
        }
        syncAppearance()
    }

    private func syncAppearance() {
        let name = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) ?? .aqua
        popover.appearance = NSAppearance(named: name)
    }

    /// - Parameter activating: falso quando il popover si apre durante un trascinamento,
    ///   per non togliere il primo piano all'app da cui arriva il file.
    func showPopover(activating: Bool = true) {
        guard let button = statusItem.button else { return }

        // Appena lanciata l'app, l'icona non ha ancora un posto nella barra dei menu
        // e il popover non saprebbe dove agganciarsi: si riprova tra un attimo.
        guard (button.window?.frame.height ?? 0) > 0 else {
            guard placementRetries < 50 else { return }
            placementRetries += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.showPopover(activating: activating)
            }
            return
        }
        placementRetries = 0

        if !popover.isShown {
            model.refreshOnOpen()
            updater.checkIfStale()
            syncAppearance()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            installMonitors()
        }
        if activating {
            NSApp.activate()
            popoverWindow?.makeKey()
        }
    }

    func closePopover() {
        popover.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        removeMonitors()
        model.screen = .main
    }

    private var popoverWindow: NSWindow? {
        popover.contentViewController?.view.window
    }

    // MARK: Chiusura

    private func installMonitors() {
        removeMonitors()

        // Un clic in un'altra app chiude il popover; un trascinamento no,
        // altrimenti non si potrebbe portare un file dal Finder all'area di rilascio.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            self?.handleOutsideClick(event.type)
        }

        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let escapeKeyCode: UInt16 = 53
            guard let self, event.keyCode == escapeKeyCode, event.window === self.popoverWindow else {
                return event
            }
            self.closePopover()
            return nil
        }
    }

    private func removeMonitors() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        outsideClickMonitor = nil
        escapeMonitor = nil
        pressLocation = nil
    }

    private func handleOutsideClick(_ type: NSEvent.EventType) {
        let location = NSEvent.mouseLocation
        switch type {
        case .leftMouseDown:
            pressLocation = location
        case .leftMouseUp:
            defer { pressLocation = nil }
            // Senza una pressione registrata è la coda del clic che ha appena
            // aperto il popover, oppure la fine di un trascinamento già in corso.
            guard let pressLocation else { return }
            // Il rilascio di un file sul popover o sull'icona non è un clic fuori.
            if popoverWindow?.frame.contains(location) == true { return }
            if statusItem.button?.window?.frame.contains(location) == true { return }
            // Se il puntatore si è spostato era un trascinamento, non un clic.
            if hypot(location.x - pressLocation.x, location.y - pressLocation.y) > 4 { return }
            closePopover()
        default:
            closePopover()
        }
    }

    // MARK: Trascinamento sull'icona

    // La finestra della barra dei menu inoltra questi messaggi al proprio delegato.

    @objc(draggingEntered:)
    func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !fileURLs(from: sender).isEmpty else { return [] }
        showPopover(activating: false)
        return .copy
    }

    @objc(draggingUpdated:)
    func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
    }

    @objc(performDragOperation:)
    func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        model.enqueue(urls)
        showPopover(activating: false)
        return true
    }

    private func fileURLs(from info: any NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }
}
