import Foundation

/// Content shared by the real extension and the in-app gallery.
struct WidgetPresentation {
    static let titles = [
        "Words to keep",
        "Your little hearts",
        "Hearts, from us both",
        "A little love today",
        "Our time together",
        "Our shared streak",
        "How they’re feeling",
        "Pinned Love Jar",
        "Song of the moment",
        "Our next milestone"
    ]
    static let subtitles = [
        "Daily note",
        "All-time love",
        "Side by side",
        "Eastern day",
        "Time & mood",
        "Keep the flame",
        "Partner mood",
        "From our jar",
        "On repeat",
        "Countdown"
    ]
    let kind: Int
    let date: Date
    let snapshot: WidgetSnapshot

    static var easternCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        return cal
    }

    /// Expressive mood phrasing shown on widgets for the other person.
    static func formatMoodLabel(_ rawId: String, fallback: String) -> String {
        let id = rawId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let fb = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = fb.lowercased()
        if id == "miss-you" || lower == "miss you" || lower == "missing you" { return "Missing you" }
        if id == "kiss" || lower == "kiss" || lower == "sending a kiss" { return "Sending a kiss" }
        if id == "thinking" || lower == "thinking" || lower == "thinking of you" { return "Thinking of you" }
        if id == "proud" || lower == "proud" || lower == "proud of you" { return "Proud of you" }
        if id == "goodnight" || lower == "goodnight" { return "Goodnight" }
        return fb
    }

    static func formatMoodSymbol(_ rawId: String, fallback: String) -> String {
        let fb = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fb.isEmpty { return fb }
        switch rawId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "miss-you": return "🥺"
        case "kiss": return "💋"
        case "thinking": return "💭"
        case "proud": return "✨"
        case "goodnight": return "🌙"
        default: return "♡"
        }
    }

    var value: WidgetSnapshot {
        var v = snapshot
        v.day = SharedHeartStreak.day(date)
        v.todayAsnat = v.ledger[v.day]?["asechka"] ?? 0
        v.todayYoussef = v.ledger[v.day]?["me"] ?? 0
        let streak = SharedHeartStreak.calculate(v.ledger, policy: ["startedOn": v.policyStarted, "seededThrough": v.policySeed, "seedDays": v.seedDays], today: v.day)
        v.days = streak.days; v.lives = streak.lives; v.todayComplete = streak.todayComplete
        return v
    }
    var title: String { kind >= 0 && kind < Self.titles.count ? Self.titles[kind] : Self.titles[0] }
    var subtitle: String { kind >= 0 && kind < Self.subtitles.count ? Self.subtitles[kind] : Self.subtitles[0] }
    var connected: Bool { snapshot.saved > 0 }
    var quote: String {
        let quotes = snapshot.quotes.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !quotes.isEmpty else { return "A little life, a lot of love." }
        return quotes[Int(date.timeIntervalSince1970 / 21600) % quotes.count]
    }
    var elapsedDays: Int { max(0, Int((date.timeIntervalSince1970 - value.since) / 86400)) }
    var clockStart: Date { Date(timeIntervalSince1970: value.since) }

    // MARK: - Complete Time Info

    var elapsedBreakdown: (years: Int, months: Int, days: Int) {
        guard value.since > 0, date >= clockStart else { return (0, 0, 0) }
        let comps = Self.easternCalendar.dateComponents([.year, .month, .day], from: clockStart, to: date)
        return (max(0, comps.year ?? 0), max(0, comps.month ?? 0), max(0, comps.day ?? 0))
    }

    var breakdownText: String {
        guard value.since > 0 else { return "Set our beginning" }
        let b = elapsedBreakdown
        var parts: [String] = []
        if b.years > 0 { parts.append("\(b.years)y") }
        if b.months > 0 || b.years > 0 { parts.append("\(b.months)m") }
        parts.append("\(b.days)d")
        return parts.joined(separator: " · ")
    }

    var sinceFormatted: String {
        guard value.since > 0 else { return "Set our beginning" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "MMM d, yyyy · h:mm a"
        return f.string(from: clockStart) + " ET"
    }

    var sinceShortDate: String {
        guard value.since > 0 else { return "—" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "MMM d, yyyy"
        return f.string(from: clockStart)
    }

    var startedTalkingDate: Date? {
        let raw = value.startedTalkingAt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f.date(from: raw)
    }

    var talkingDays: Int {
        guard let talking = startedTalkingDate else { return 0 }
        return max(0, Int(date.timeIntervalSince(talking) / 86400))
    }

    var talkingDateShort: String {
        guard let talking = startedTalkingDate else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "MMM d"
        return f.string(from: talking)
    }

    private func nextRecurring(yearly: Bool) -> (dateText: String, daysRemaining: Int) {
        guard value.since > 0 else { return ("—", 0) }
        let cal = Self.easternCalendar
        let component: Calendar.Component = yearly ? .year : .month
        var count = max(1, cal.dateComponents([component], from: clockStart, to: date).value(for: component) ?? 1)
        var next = cal.date(byAdding: component, value: count, to: clockStart) ?? date
        if next <= date {
            count += 1
            next = cal.date(byAdding: component, value: count, to: clockStart) ?? date
        }
        let daysLeft = max(0, Int(ceil(next.timeIntervalSince(date) / 86400.0)))
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "MMM d"
        return (f.string(from: next), daysLeft)
    }

    var nextMonthInfo: (dateText: String, daysRemaining: Int) { nextRecurring(yearly: false) }
    var nextYearInfo: (dateText: String, daysRemaining: Int) { nextRecurring(yearly: true) }

    var nextMilestoneInfo: (label: String, remaining: Int, progress: Double) {
        let d = elapsedDays
        let marks = [50, 100, 150, 180, 200, 250, 300, 365, 500, 730, 1000, 1095, 1460, 1825]
        let next = marks.first { $0 > d } ?? (((d / 365) + 1) * 365)
        let prev = marks.last { $0 <= d } ?? 0
        let rem = max(1, next - d)
        let progress = min(1.0, max(0.08, Double(d - prev) / Double(max(1, next - prev))))
        let label = next == 365 ? "1 yr" : (next % 365 == 0 ? "\(next / 365)y" : "\(next)d")
        return (label, rem, progress)
    }

    // MARK: - Partner-Only Mood & Status Presentation (Never Substitutes Own Mood)

    var resolvedPartnerName: String {
        if !value.partnerName.isEmpty { return value.partnerName }
        return value.actor == "asnat" ? "Youssef" : "Asnat"
    }

    var resolvedPartnerMoodLabel: String {
        Self.formatMoodLabel(value.partnerMoodId, fallback: value.partnerMoodLabel)
    }

    var resolvedPartnerMoodSymbol: String {
        Self.formatMoodSymbol(value.partnerMoodId, fallback: value.partnerMoodSymbol)
    }

    var hasPartnerMood: Bool {
        !resolvedPartnerMoodLabel.isEmpty || !value.partnerVibe.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var partnerMoodChip: String {
        if !resolvedPartnerMoodLabel.isEmpty {
            return "\(resolvedPartnerMoodSymbol) \(resolvedPartnerName) · \(resolvedPartnerMoodLabel)"
        }
        return value.partnerVibe.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var partnerMoodTimeText: String {
        let raw = value.partnerMoodSentAt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "" }
        let formatted = WidgetSnapshot.time(raw)
        return formatted == "No hearts yet" ? "" : formatted
    }

    var partnerStatusLine: String {
        value.partnerStatus.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Strictly shows the other person's mood (never falls back to the signed-in user's own mood).
    var primaryMoodChip: String { partnerMoodChip }

    /// Strictly shows the other person's status note or mood on widgets.
    var statusLine: String {
        if !partnerStatusLine.isEmpty { return partnerStatusLine }
        return partnerMoodChip
    }

    // MARK: - Pinned Love Jar & Song of the Moment Helpers

    var hasPinnedNote: Bool {
        !value.pinnedNoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var pinnedAuthorDisplay: String {
        let raw = value.pinnedNoteAuthor.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.lowercased() == "asnat" || raw.lowercased() == "asechka" { return "Asnat" }
        if raw.lowercased() == "youssef" || raw.lowercased() == "me" { return "Youssef" }
        return raw.isEmpty ? "Love Jar" : raw
    }

    var hasSong: Bool {
        !value.songTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var songPickerDisplay: String {
        let raw = value.songActor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if raw == "asnat" || raw == "asechka" { return "Picked by Asnat" }
        if raw == "youssef" || raw == "me" { return "Picked by Youssef" }
        return "On repeat right now"
    }

    // MARK: - Standard Two-Column Presentation

    var leftLabel: String {
        switch kind {
        case 1: return value.actor == "asnat" ? "Asnat" : "Youssef"
        case 2, 3: return "Asnat"
        case 4: return "Together"
        case 5: return "Our streak"
        case 6: return resolvedPartnerName
        case 7: return pinnedAuthorDisplay
        case 8: return "On repeat"
        case 9: return "Next month"
        default: return "Our streak"
        }
    }
    var leftValue: String {
        let n = WidgetSnapshot.number
        switch kind {
        case 1: return n(value.actor == "asnat" ? value.asnat : value.youssef) + " ♡"
        case 2: return n(value.asnat) + " ♡"
        case 3: return n(value.todayAsnat) + " ♡"
        case 4: return value.since > 0 ? n(elapsedDays) : "—"
        case 5: return n(value.days)
        case 6: return hasPartnerMood ? resolvedPartnerMoodLabel : "No mood yet"
        case 7: return hasPinnedNote ? value.pinnedNoteText : "Pin a note in Love Jar"
        case 8: return hasSong ? value.songTitle : "Pick a song"
        case 9: return nextMonthInfo.dateText
        default: return n(value.days)
        }
    }
    var leftNote: String {
        switch kind {
        case 1: return "all hearts sent"
        case 2: return WidgetSnapshot.time(value.lastAsnat)
        case 3: return "hearts today"
        case 4: return "days · \(breakdownText)"
        case 5: return "days together"
        case 6: return !partnerMoodTimeText.isEmpty ? partnerMoodTimeText : "Waiting for \(resolvedPartnerName) ♡"
        case 7: return hasPinnedNote ? "From \(pinnedAuthorDisplay) ♡" : "Open Love Jar"
        case 8: return hasSong ? value.songArtist : "Tap to choose on Home"
        case 9: return nextMonthInfo.daysRemaining == 0 ? "Today ♡" : "in \(nextMonthInfo.daysRemaining)d"
        default: return "days together"
        }
    }
    var rightLabel: String {
        switch kind {
        case 1: return "Last sent"
        case 2, 3: return "Youssef"
        case 4: return "And counting"
        case 5: return "Saved lives"
        case 6: return "Status note"
        case 7: return "Saved"
        case 8: return "Note"
        case 9: return "Anniversary"
        default: return "Saved lives"
        }
    }
    var rightValue: String {
        switch kind {
        case 1: return WidgetSnapshot.time(value.actor == "asnat" ? value.lastAsnat : value.lastYoussef)
        case 2: return WidgetSnapshot.number(value.youssef) + " ♡"
        case 3: return WidgetSnapshot.number(value.todayYoussef) + " ♡"
        case 4: return value.since > 0 ? "" : "Set our beginning"
        case 5: return WidgetSnapshot.number(value.lives) + " ✦"
        case 6: return !partnerStatusLine.isEmpty ? partnerStatusLine : "—"
        case 7: return WidgetSnapshot.time(value.pinnedNoteAt)
        case 8: return value.songNote.isEmpty ? songPickerDisplay : value.songNote
        case 9: return nextYearInfo.dateText
        default: return WidgetSnapshot.number(value.lives) + " ✦"
        }
    }
    var rightNote: String {
        switch kind {
        case 1: return "a little love, kept close"
        case 2: return WidgetSnapshot.time(value.lastYoussef)
        case 3: return "hearts today · ET"
        case 4: return "hours · minutes · seconds"
        case 5: return value.todayComplete ? "Today is covered ♡" : "Send a heart today"
        case 6: return "Only \(resolvedPartnerName)’s live status"
        case 7: return "Pinned to Home"
        case 8: return songPickerDisplay
        case 9: return nextYearInfo.daysRemaining == 0 ? "Today ♡" : "in \(nextYearInfo.daysRemaining)d"
        default: return value.todayComplete ? "Today is covered ♡" : "Send a heart today"
        }
    }
}
