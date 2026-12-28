import AppIntents
import Foundation
import WidgetKit

struct WakePCIntent: AppIntent {
    static var title: LocalizedStringResource { "Wake PC" }
    static var description: IntentDescription {
        IntentDescription("Sends a Wake-on-LAN signal to your Windows PC over your home network.")
    }
    static var openAppWhenRun: Bool { false }
    static var authenticationPolicy: IntentAuthenticationPolicy { .alwaysAllowed }

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let config = WakeConfig.load()
        do {
            let result = try await WakeOnLAN.wake(config)
            WakeRecord(date: result.sentAt, succeeded: true, message: result.summary).save()
            WidgetCenter.shared.reloadAllTimelines()
            NotificationCenter.default.post(name: .wakePCDidAttempt, object: nil)

            if result.broadcastTargets.isEmpty {
                return .result(dialog: "Direct packet sent. iOS blocked the broadcast, so your PC may not wake.")
            }
            return .result(dialog: "Magic packet sent.")
        } catch {
            if !(error is CancellationError) {
                WakeRecord(date: Date(), succeeded: false, message: error.localizedDescription).save()
                WidgetCenter.shared.reloadAllTimelines()
                NotificationCenter.default.post(name: .wakePCDidAttempt, object: nil)
            }
            throw error
        }
    }
}

extension Notification.Name {
    static let wakePCDidAttempt = Notification.Name("WakePC.didAttempt")
}

#if !WIDGET_EXTENSION
struct WakePCShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WakePCIntent(),
            phrases: [
                "Wake my PC in \(.applicationName)",
                "Turn on my PC in \(.applicationName)",
                "Wake my PC with \(.applicationName)",
                "\(.applicationName) wake my PC"
            ],
            shortTitle: "Wake PC",
            systemImageName: "power"
        )
    }
}
#endif
