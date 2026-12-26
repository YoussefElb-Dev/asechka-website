import Foundation

/// A bounded, display-only projection. No full ledger, quote library or sealed messages.
struct WatchSnapshot: Codable, Equatable {
    let actor: String
    let day: String
    let todayAsnat: Int
    let todayYoussef: Int
    let days: Int
    let lives: Int
    let todayComplete: Bool
    let partnerVibe: String
    let partnerStatus: String
    let pinnedNote: String
    let quote: String
    let saved: Date

    var partner: String { actor == "asnat" ? "Youssef" : "Asnat" }
    var mine: Int { actor == "asnat" ? todayAsnat : todayYoussef }
    var theirs: Int { actor == "asnat" ? todayYoussef : todayAsnat }

    static func easternDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/New_York")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    // Only check for a stale or mismatched profile here. The server verifies the signature.
    static func matches(_ token: String, actor: String, now: Date = Date()) -> Bool {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard actor == "asnat" || actor == "youssef", parts.count == 5,
              parts[0] == "w1", parts[1] == actor, let expires = Int(parts[2]) else { return false }
        return expires > Int(now.timeIntervalSince1970)
    }

    /// GET returns a widget projection. POST returns the shared state and heart receipts.
    func updating(from data: Data, operation: String? = nil, now: Date = Date()) throws -> Self {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        let streak: [String: Any]
        let date: String
        let a: Int, y: Int
        if let operation {
            guard (json["heartReceipts"] as? [String])?.contains(operation) == true,
                  let state = json["streakStatus"] as? [String: Any], let today = state["today"] as? String,
                  let ledger = json["heartDays"] as? [String: [String: Int]] else {
                throw URLError(.cannotParseResponse)
            }
            streak = state
            date = today
            a = ledger[today]?["asechka"] ?? 0
            y = ledger[today]?["me"] ?? 0
        } else {
            guard json["actor"] as? String == actor, let today = json["day"] as? String,
                  let asnat = json["todayAsnat"] as? Int, let youssef = json["todayYoussef"] as? Int else {
                throw URLError(.cannotParseResponse)
            }
            streak = json
            date = today
            a = asnat
            y = youssef
        }
        guard !date.isEmpty, let days = streak["days"] as? Int, let lives = streak["lives"] as? Int,
              let covered = streak["todayComplete"] as? Bool else { throw URLError(.cannotParseResponse) }
        let other = actor == "asnat" ? "me" : "asechka"
        let mood = (json["heartVibes"] as? [String: Any])?[other] as? [String: Any]
        let note = (json["statusNotes"] as? [String: Any])?[other] as? [String: Any]
        let pinned = json["pinnedNote"] as? [String: Any]
        let label = mood?["label"] as? String ?? ""
        let symbol = mood?["symbol"] as? String ?? ""
        let status = note?["text"] as? String ?? ""
        let text = pinned?["mode"] as? String == "jar" ? (pinned?["text"] as? String ?? "") : ""
        return Self(actor: actor, day: date, todayAsnat: a, todayYoussef: y,
                    days: days, lives: lives, todayComplete: covered,
                    partnerVibe: label.isEmpty ? "" : "\(symbol) \(partner) · \(label)",
                    partnerStatus: status.isEmpty ? "" : "\(partner): “\(status)”",
                    pinnedNote: String(text.prefix(280)), quote: quote, saved: now)
    }
}
