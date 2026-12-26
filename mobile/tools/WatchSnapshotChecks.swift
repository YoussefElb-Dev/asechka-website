import Foundation

@main enum WatchSnapshotChecks {
    static func main() throws {
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        let day = WatchSnapshot.easternDay(time)
        let token = "w1.asnat.1800000001.sample.sample"
        precondition(WatchSnapshot.matches(token, actor: "asnat", now: time))
        precondition(!WatchSnapshot.matches(token, actor: "youssef", now: time))
        precondition(!WatchSnapshot.matches(token, actor: "asnat", now: time.addingTimeInterval(1)))
        for actor in ["asnat", "youssef"] {
            let start = WatchSnapshot(actor: actor, day: day, todayAsnat: 0, todayYoussef: 0,
                                      days: 1, lives: 2, todayComplete: false, partnerVibe: "",
                                      partnerStatus: "", pinnedNote: "", quote: "Test", saved: time)
            let encoded = try JSONEncoder().encode(start)
            let decoded = try JSONDecoder().decode(WatchSnapshot.self, from: encoded)
            precondition(decoded == start)
            let get: [String: Any] = [
                "actor": actor, "day": day, "todayAsnat": 3, "todayYoussef": 7,
                "days": 2, "lives": 2, "todayComplete": true,
                "statusNotes": ["me": ["text": "Blue"], "asechka": ["text": "Pink"]],
                "pinnedNote": ["mode": "jar", "text": "Keep"]
            ]
            let fresh = try start.updating(from: JSONSerialization.data(withJSONObject: get))
            precondition(fresh.mine == (actor == "asnat" ? 3 : 7))
            precondition(fresh.partnerStatus.contains(actor == "asnat" ? "Blue" : "Pink"))
            precondition(fresh.pinnedNote == "Keep")
            var wrong = get
            wrong["actor"] = actor == "asnat" ? "youssef" : "asnat"
            let mismatch = try JSONSerialization.data(withJSONObject: wrong)
            precondition((try? fresh.updating(from: mismatch)) == nil)
            let post: [String: Any] = [
                "heartReceipts": ["tap"], "heartDays": [day: ["asechka": 4, "me": 8]],
                "streakStatus": ["today": day, "days": 3, "lives": 1, "todayComplete": true] as [String: Any],
                "pinnedNote": ["mode": "secret", "text": "Hidden"]
            ]
            let response = try JSONSerialization.data(withJSONObject: post)
            let sent = try fresh.updating(from: response, operation: "tap")
            precondition(sent.mine == fresh.mine + 1 && sent.days == 3 && sent.lives == 1 && sent.todayComplete)
            precondition(sent.pinnedNote.isEmpty && sent.partnerStatus.isEmpty)
            precondition((try? fresh.updating(from: response, operation: "different")) == nil)
        }
        print("Verified Watch pairing data, both profiles, signed snapshot and quick-heart response handling.")
    }
}
