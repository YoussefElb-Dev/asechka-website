import Foundation
import Combine
import WatchConnectivity

/// The phone supplies a scoped credential over the paired session. The Watch
/// can then refresh and send a heart over its own network connection.
@MainActor
final class WatchLink: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchLink()
    @Published private(set) var snapshot: WatchSnapshot?
    @Published private(set) var linkState = "Connecting to iPhone…"
    @Published private(set) var lastSent = ""
    @Published private(set) var sending = false
    @Published private(set) var refreshing = false
    @Published private(set) var pendingID: String?

    private let network = URLSession(configuration: .ephemeral)
    private let endpoint = "https://asechka-website.youssef-elboraei-2010.workers.dev/api/together"
    private var token: String?
    private var rejectedToken: String?
    private var generation = 0
    private var lastRefresh = Date.distantPast
    private var lastContext = Date.distantPast

    func activate() {
        let session = WCSession.default
        if session.delegate == nil { session.delegate = self }
        if session.activationState == .activated {
            receiveLatest()
        } else if session.activationState == .notActivated {
            session.activate()
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if activationState == .activated { self.receiveLatest() }
            else { self.linkState = "Open Asechka on iPhone to reconnect." }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.receiveLatest() }
    }

    private func reset() {
        generation += 1
        token = nil
        snapshot = nil
        lastContext = .distantPast
        lastRefresh = .distantPast
        pendingID = nil
        lastSent = ""
        sending = false
        refreshing = false
        linkState = "Open Asechka on iPhone to reconnect."
    }

    private func receiveLatest() {
        let context = WCSession.default.receivedApplicationContext
        guard context["clear"] as? Bool != true,
              let data = context["watchSnapshot"] as? Data,
              let value = try? JSONDecoder().decode(WatchSnapshot.self, from: data),
              let credential = context["token"] as? String, credential != rejectedToken,
              WatchSnapshot.matches(credential, actor: value.actor) else {
            reset()
            return
        }
        if snapshot?.actor != value.actor { reset() }
        token = credential
        if value.saved > lastContext {
            lastContext = value.saved
            if value.saved > (snapshot?.saved ?? .distantPast) { snapshot = value }
            linkState = "Heart link ready"
        }
        if Date().timeIntervalSince(lastRefresh) > 60 {
            Task { await self.refresh() }
        }
    }

    func refresh() async {
        guard snapshot != nil else { activate(); return }
        guard !sending, !refreshing else { return }
        lastRefresh = Date()
        await request(operation: nil)
    }

    func sendHeart() async {
        guard !sending, !refreshing, snapshot != nil else { return }
        // A retry after a dropped acknowledgement must refer to the same tap.
        let id = pendingID ?? UUID().uuidString.lowercased()
        pendingID = id
        await request(operation: id)
    }

    private func request(operation: String?) async {
        guard let current = snapshot, let credential = token,
              WatchSnapshot.matches(credential, actor: current.actor) else { reset(); return }
        let visit = generation
        let query = operation == nil ? "?actor=\(current.actor)&actorKnown=1" : ""
        guard let url = URL(string: endpoint + query) else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(credential, forHTTPHeaderField: "X-Asechka-Widget-Token")
        if let operation {
            sending = true
            lastSent = "Sending…"
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("1", forHTTPHeaderField: "X-Asechka-Together")
            let payload: [String: Any] = ["action": "sendHeart", "operationId": operation, "count": 1]
            request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        } else {
            refreshing = true
        }
        defer {
            if visit == generation { sending = false; refreshing = false }
        }
        do {
            let (data, response) = try await network.data(for: request)
            guard visit == generation else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 || status == 403 {
                if credential == token { rejectedToken = credential; reset() }
                else if operation != nil { lastSent = "Link updated. Retry your heart." }
                return
            }
            guard status == 200 else { throw URLError(.badServerResponse) }
            let updated = try current.updating(from: data, operation: operation)
            if operation != nil || snapshot?.saved == current.saved { snapshot = updated }
            linkState = "Heart link ready"
            if operation != nil {
                pendingID = nil
                lastSent = "Heart sent ♡"
            }
        } catch {
            guard visit == generation else { return }
            if operation != nil { lastSent = "Send unconfirmed. Tap to retry." }
            else { linkState = "Offline · last update shown" }
        }
    }
}
