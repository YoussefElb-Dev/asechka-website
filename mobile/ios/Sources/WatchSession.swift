import Foundation
import WatchConnectivity

/// Hold the latest change through asynchronous activation and Watch installation.
@MainActor
final class WatchSession: NSObject, WCSessionDelegate {
    private static let shared = WatchSession()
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
        if activationState == .activated { Task { @MainActor in self.publish() } }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.publish() }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { Task { @MainActor in self.publish() } }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
