import Foundation
import WatchConnectivity
import Combine

/// Hold the latest change through asynchronous activation and Watch installation.
@MainActor
final class WatchSession: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchSession()
    @Published private(set) var installation = "Checking Apple Watch…"
    @Published private(set) var guidance = ""

    func checkInstallation() {
        guard WCSession.isSupported() else {
            installation = "Watch pairing unavailable"
            guidance = "Check this on the iPhone paired with your Apple Watch."
            return
        }
        let session = WCSession.default
        guard session.activationState == .activated else {
            installation = "Checking Apple Watch…"
            guidance = "Keep your paired iPhone and Watch nearby."
            Self.activatePhone()
            return
        }
        if !session.isPaired {
            installation = "No paired Apple Watch"
            guidance = "Pair your Watch with this iPhone in the Watch app first."
        } else if !session.isWatchAppInstalled {
            installation = "Paired · Asechka isn’t installed"
            guidance = "Open Watch → My Watch → Apps → Available Apps and tap Install next to Asechka. If missing, check that the signer kept and provisioned the Watch companion."
        } else {
            installation = "Asechka is installed on Apple Watch"
            guidance = "Open Asechka on the Watch and tap refresh. Updates may take a moment."
        }
    }
    private var latest: [String: Any]?

    static func activatePhone() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = shared
        if session.activationState == .notActivated { session.activate() }
    }

    static func pushSnapshot(_ value: WidgetSnapshot, token: String?) {
        guard WCSession.isSupported(), let token, WatchSnapshot.matches(token, actor: value.actor) else { return }
        let snapshot = WatchSnapshot(
            actor: value.actor, day: value.day, todayAsnat: value.todayAsnat, todayYoussef: value.todayYoussef,
            days: value.days, lives: value.lives, todayComplete: value.todayComplete,
            partnerVibe: value.partnerVibe, partnerStatus: value.partnerStatus,
            pinnedNote: String(value.pinnedNoteText.prefix(280)),
            quote: String((value.quotes.first ?? "").prefix(240)), saved: Date())
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        shared.latest = ["watchSnapshot": data, "token": token]
        shared.publish()
    }

    static func clear() {
        shared.latest = ["clear": true]
        shared.publish()
    }

    private func publish() {
        guard WCSession.isSupported(), let latest else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        // updateApplicationContext coalesces changes while the watch is out of range.
        try? session.updateApplicationContext(latest)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if activationState == .activated {
                self.checkInstallation()
                self.publish()
            } else {
                self.installation = "Couldn’t check Apple Watch"
                self.guidance = "Bring the paired Watch nearby and check again."
            }
        }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.checkInstallation()
            self.publish()
        }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { Task { @MainActor in self.publish() } }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
