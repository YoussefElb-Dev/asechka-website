import Foundation
import Combine
import WatchConnectivity

/// Receives the widget snapshot and signed widget token from the iPhone.
/// The watch keeps its own copy so it can read and send hearts while the phone is away.
@MainActor
final class WatchLink: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchLink()

    @Published private(set) var snapshot: WidgetSnapshot = WidgetSnapshot.load()
    @Published private(set) var token: String? = WidgetSnapshot.loadWidgetToken()
    @Published private(set) var sending = false
    @Published private(set) var lastSent = ""

    private var active: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    func activate() {
        guard let session = active else { return }
        session.delegate = self
        session.activate()
        apply(session.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let payload = applicationContext
        Task { @MainActor in self.apply(payload) }
    }

    private func apply(_ payload: [String: Any]) {
        if let raw = payload["snapshot"] as? Data,
           let decoded = try? JSONDecoder().decode(WidgetSnapshot.self, from: raw) {
            snapshot = decoded
        }
        if let raw = payload["token"] as? String, !raw.isEmpty {
            token = raw
            WidgetSnapshot.saveWidgetToken(raw)
        }
    }

    func sendHeart() async {
        guard !sending else { return }
        guard let token, !token.isEmpty else {
            lastSent = "Open Asechka on your phone once."
            return
        }
        guard let url = URL(string: "https://asechka-website.youssef-elboraei-2010.workers.dev/api/together") else { return }
        sending = true
        defer { sending = false }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "X-Asechka-Together")
        request.setValue(token, forHTTPHeaderField: "X-Asechka-Widget-Token")
        let body: [String: Any] = ["action": "sendHeart", "count": 1, "operationId": UUID().uuidString.lowercased()]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status), let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                lastSent = "A little heart sent ♡"
                if let a = json["asnat"] as? Int { snapshot.asnat = a }
                if let y = json["youssef"] as? Int { snapshot.youssef = y }
            } else if status == 401 || status == 403 {
                lastSent = "Open Asechka to reconnect."
            } else {
                lastSent = "Couldn’t send just now."
            }
        } catch {
            lastSent = "No connection right now."
        }
    }
}
