import ServiceManagement

/// Avvio automatico al login.
@MainActor
public protocol LoginItemControlling {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

/// Registra l'app stessa tra gli elementi di login (Impostazioni di Sistema › Generali).
public struct SystemLoginItem: LoginItemControlling {
    public init() {}

    public var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

/// Usato da test e anteprime.
public final class FakeLoginItem: LoginItemControlling {
    public var isEnabled: Bool

    public init(isEnabled: Bool = false) {
        self.isEnabled = isEnabled
    }

    public func setEnabled(_ enabled: Bool) throws {
        isEnabled = enabled
    }
}
