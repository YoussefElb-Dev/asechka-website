import SwiftUI

// Compare the mutation timestamp, not the time the streak was calculated.
enum TogetherSnapshot {
    static func accepts(_ incoming: [String: Any], replacing saved: [String: Any], now: Date = Date()) -> Bool {
        guard let current = BookDates.instant(saved["updatedAt"] as? String ?? ""),
              current.timeIntervalSince(now) <= 60 else { return true }
        guard let next = BookDates.instant(incoming["updatedAt"] as? String ?? "") else { return false }
        return next >= current
    }
}

extension PendingChange {
    var fields: [String:Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String:Any] ?? [:] }
    var displayName: String {
        let action = fields["action"] as? String ?? ""
        if action.hasSuffix("VoiceNote") || action == "markVoiceNoteListened" { return "Voice note" }
        if action.hasSuffix("Message") { return "Love Jar" }
        if action.hasSuffix("DateIdea") { return "Date Night" }
        if action.hasSuffix("Prompt") { return "Daily question" }
        if action.hasSuffix("Photo") { return "Photo" }
        if action == "sendHeart" { return "Heart" }
        if action == "sendNudge" { return "Nudge" }
        switch path {
        case "/api/memories": return "Memories"
        case "/api/music": return "Music"
        case "/api/keepsakes": return "Keepsakes"
        case "/api/journal": return "Journal"
        default: return "Our days"
        }
    }
    var recoverableText: String {
        let value = fields
        return ["title", "caption", "text", "note", "meaning", "story", "ingredients", "steps", "place"]
            .compactMap { value[$0] as? String }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

struct PendingChangesSection: View {
    @EnvironmentObject private var store: UniverseStore
    @State private var removal: PendingChange?
    var body: some View {
        Section("Saved changes") {
            if store.pending.isEmpty {
                Label("Saved on this phone", systemImage: "checkmark.circle")
            }
            ForEach(store.pending) { change in
                VStack(alignment: .leading, spacing: 8) {
                    Text(change.displayName).font(.headline)
                    Label(store.deliveryLabel(change), systemImage: change.error == nil ? "clock" : "exclamationmark.triangle")
                    if let date = BookDates.instant(change.createdAt) {
                        Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                    }
                    if let reason = change.error {
                        Text(reason).font(.callout)
                        let draft = change.recoverableText
                        if !draft.isEmpty {
                            Text(draft).textSelection(.enabled)
                            Button("Copy unsent text") { UIPasteboard.general.string = draft }
                        }
                        Button("Discard this queued change", role: .destructive) { removal = change }
                    }
                    if store.canRetry(change) {
                        Button("Retry now") { Touch.tap(); store.retry(change) }
                            .accessibilityHint("Retry this change without making a second copy")
                    }
                }
                .buttonStyle(.borderless).padding(.vertical, 6)
            }
        }
        .confirmationDialog("Discard this change from this phone?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }), titleVisibility: .visible, presenting: removal
        ) { change in
            Button("Discard change", role: .destructive) { store.discard(change) }
            Button("Keep change", role: .cancel) {}
        } message: { _ in Text("The unsent draft and any attached recording or photo will leave the queue. This cannot be undone.") }
    }
}
