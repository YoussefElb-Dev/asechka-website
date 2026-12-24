import Foundation
import WatchConnectivity

/// Activates and manages the Watch connectivity session. The watch receives the widget
/// snapshot and signed token from the phone, letting it send quick hearts even when
/// the phone is not directly reachable.
enum WatchSession {
    private static var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    static func activatePhone() {
        guard let s = session, s.activationState == .notActivated else { return }
        s.delegate = WatchDelegate.shared
        s.activate()
    }

    /// Sends the current widget snapshot and token to the watch for independent operation.
    static func pushSnapshot(_ snapshot: WidgetSnapshot, token: String?) {
        guard let s = session, s.activationState == .activated else { return }
        var payload: [String: Any] = ["snapshot": (try? JSONEncoder().encode(snapshot))]
        if let token, !token.isEmpty { payload["token"] = token }
        guard !payload.isEmpty else { return }
        do {
            try s.updateApplicationContext(payload)
        } catch {
            // Best effort: watch may be offline or the phone is locked
        }
    }
}

private final class WatchDelegate: NSObject, WCSessionDelegate {
    static let shared = WatchDelegate()

    private override init() { super.init() }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {}

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        // One-way link: the phone pushes the snapshot; the watch never triggers a phone refresh.
    }
}