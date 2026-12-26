import Foundation
import Combine
import WatchConnectivity

@MainActor
final class WatchLink: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchLink()
    @Published private(set) var snapshot: WidgetSnapshot = WidgetSnapshot.load()
    @Published private(set) var token: String? = WidgetSnapshot.loadWidgetToken()
    @Published private(set) var sending = false
    @Published private(set) var lastSent = ""
    @Published private(set) var linkState = "Connecting to iPhone…"
    @Published private(set) var lastUpdated = ""
    private var active: WCSession? { WCSession.isSupported() ? WCSession.default : nil }
    func activate() {
        guard let session = active else { linkState = "Watch link unavailable"; return }
        session.delegate = self; session.activate(); apply(session.receivedApplicationContext)
        if session.activationState == .activated { linkState = token == nil ? "Open Asechka on iPhone" : "Heart link ready" }
    }
    func refresh() { snapshot = WidgetSnapshot.load(); token = WidgetSnapshot.loadWidgetToken(); lastUpdated = stamp(Date()); activate() }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if error != nil { linkState = "Open Asechka on iPhone" } else { linkState = token == nil ? "Open Asechka on iPhone" : "Heart link ready"; apply(session.receivedApplicationContext) }
        }
    }
    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { Task { @MainActor in self.apply(applicationContext) } }
    private func apply(_ payload: [String: Any]) {
        if let raw = payload["snapshot"] as? Data, let decoded = try? JSONDecoder().decode(WidgetSnapshot.self, from: raw) { snapshot = decoded; WidgetSnapshot.saveLocalCache(decoded); lastUpdated = stamp(Date()) }
        if let raw = payload["token"] as? String, !raw.isEmpty { token = raw; WidgetSnapshot.saveWidgetToken(raw) }
        linkState = token == nil ? "Open Asechka on iPhone" : "Heart link ready"
    }
    func sendHeart() async {
        guard !sending else { return }
        guard let token, !token.isEmpty else { lastSent = "Open Asechka on your iPhone once."; linkState = "Open Asechka on iPhone"; return }
        guard let url = URL(string: "https://asechka-website.youssef-elboraei-2010.workers.dev/api/together") else { lastSent = "Couldn’t connect just now."; return }
        sending = true; lastSent = "Sending…"; defer { sending = false }
        var request = URLRequest(url: url); request.httpMethod = "POST"; request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type"); request.setValue("1", forHTTPHeaderField: "X-Asechka-Together"); request.setValue(token, forHTTPHeaderField: "X-Asechka-Widget-Token")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["action":"sendHeart","count":1,"operationId":UUID().uuidString.lowercased()])
        do {
            let (data, response) = try await URLSession.shared.data(for: request); let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status), let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                if let a = json["asnat"] as? Int { snapshot.asnat = a }; if let y = json["youssef"] as? Int { snapshot.youssef = y }; if let days = json["days"] as? Int { snapshot.days = days }; if let lives = json["lives"] as? Int { snapshot.lives = lives }
                snapshot.todayComplete = true; snapshot.saved = Date().timeIntervalSince1970; WidgetSnapshot.saveLocalCache(snapshot); lastSent = "A little heart sent ♡"; lastUpdated = stamp(Date())
            } else if status == 401 || status == 403 { lastSent = "Open Asechka to reconnect."; linkState = "Open Asechka on iPhone" } else { lastSent = "Couldn’t send just now." }
        } catch { lastSent = "No connection right now." }
    }
    private func stamp(_ date: Date) -> String { let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US"); formatter.timeZone = TimeZone(identifier: "America/New_York"); formatter.dateFormat = "h:mm a"; return "Updated (formatter.string(from: date)) ET" }
}
