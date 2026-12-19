import Foundation

struct HomeDigest {
    let actor: String
    var ids: Set<String> = []
    var noteCount = 0
    var voiceCount = 0
    var partnerAnswered = false
    var spin: DateSpin?
}

extension UniverseStore {
    // Only acknowledge the events actually shown. Late arrivals can have an older timestamp.
    func homeDigest(now: Date = Date()) -> HomeDigest {
        var result = HomeDigest(actor: actor)
        let seen = acknowledgedEvents
        let other = actor == "asnat" ? "youssef" : "asnat"
        for item in littleMessages where item.to == actor && item.closedAt == nil && item.pending != true {
            let id = "note:" + item.id
            if !seen.contains(id) { result.ids.insert(id); result.noteCount += 1 }
        }
        for item in voiceNotes where item.to == actor && item.listenedBy?[actor] == nil {
            let id = "voice:" + item.id
            if !seen.contains(id) { result.ids.insert(id); result.voiceCount += 1 }
        }
        if let question = dailyPrompt, question.day == HeartLedger.day(now),
           question.answers[actor]?.answered != true, let answer = question.answers[other], answer.answered {
            let id = "reply:" + question.day + ":" + (answer.answeredAt ?? "")
            if !seen.contains(id) { result.ids.insert(id); result.partnerAnswered = true }
        }
        if let spin = dateSpin, spin.pickedBy == other, let at = spin.pickedAt, let date = BookDates.instant(at),
           (0..<129600).contains(now.timeIntervalSince(date)) {
            let id = "spin:" + (spin.id ?? at)
            if !seen.contains(id) { result.ids.insert(id); result.spin = spin }
        }
        return result
    }

    func acknowledge(_ digest: HomeDigest) throws {
        guard actor == digest.actor else { return }
        var retained = acknowledgedEvents.intersection(Set(littleMessages.map { "note:" + $0.id } + voiceNotes.map { "voice:" + $0.id }))
        if let day = dailyPrompt?.day { retained.formUnion(acknowledgedEvents.filter { $0.hasPrefix("reply:" + day + ":") }) }
        if let spin = dateSpin {
            let id = "spin:" + (spin.id ?? spin.pickedAt ?? "")
            if acknowledgedEvents.contains(id) { retained.insert(id) }
        }
        retained.formUnion(digest.ids)
        try vault.save("home-seen:" + actor, Array(retained))
        acknowledgedEvents = retained
    }
}
