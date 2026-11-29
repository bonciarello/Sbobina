import AppKit
import SbobinaKit
import UserNotifications

/// Avvisa quando un file è pronto mentre il popover è chiuso.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private nonisolated static let pathKey = "path"

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func jobFinished(_ job: TranscriptionJob) {
        let content = UNMutableNotificationContent()
        switch job.state {
        case .done(let file):
            content.title = "Trascrizione completata"
            content.body = file.lastPathComponent
            content.userInfo = [Self.pathKey: file.path]
        case .failed(let message):
            content.title = "Trascrizione non riuscita"
            content.body = "\(job.name): \(message)"
        default:
            return
        }

        let request = UNNotificationRequest(identifier: job.id.uuidString, content: content, trigger: nil)
        Task {
            // Il permesso viene chiesto alla prima trascrizione conclusa, non al lancio.
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            try? await center.add(request)
        }
    }

    /// Un clic sulla notifica apre il file di testo.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let path = response.notification.request.content.userInfo[Self.pathKey] as? String else { return }
        await MainActor.run {
            _ = NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }
}
