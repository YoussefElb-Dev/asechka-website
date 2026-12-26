import SwiftUI

struct WatchRootView: View {
    @StateObject private var link = WatchLink.shared
    @Environment(\.scenePhase) private var phase
    @State private var heartPulse = false
    private var streak: SharedHeartStreak { SharedHeartStreak.calculate(link.snapshot.ledger, today: link.snapshot.day.isEmpty ? SharedHeartStreak.day() : link.snapshot.day) }
    private var todayMine: Int { link.snapshot.actor == "asnat" ? link.snapshot.todayAsnat : link.snapshot.todayYoussef }
    private var todayPartner: Int { link.snapshot.actor == "asnat" ? link.snapshot.todayYoussef : link.snapshot.todayAsnat }
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack { Text("asechka.").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(WatchPalette.violet); Spacer(); Button { link.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain).accessibilityLabel("Refresh watch data") }
                Text(link.linkState).font(.system(size: 9, weight: .semibold)).foregroundStyle(link.token == nil ? WatchPalette.muted : WatchPalette.violet).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) { stat("(todayMine)", "Your hearts", WatchPalette.violet); stat("(todayPartner)", "Their hearts", WatchPalette.pink) }
                VStack(spacing: 2) { Text("(streak.days)").font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(WatchPalette.violet); Text(streak.todayComplete ? "days together · today covered ♡" : "days together · send a heart").font(.system(size: 10)).foregroundStyle(WatchPalette.muted).multilineTextAlignment(.center) }.frame(maxWidth: .infinity).padding(.vertical, 8).background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 16))
                Button { withAnimation(.easeOut(duration: 0.18)) { heartPulse = true }; Task { await link.sendHeart() }; Task { try? await Task.sleep(for: .milliseconds(420)); withAnimation(.easeOut(duration: 0.18)) { heartPulse = false } } } label: { HStack(spacing: 7) { Image(systemName: link.sending ? "heart.circle" : "heart.fill").scaleEffect(heartPulse ? 1.22 : 1); Text(link.sending ? "Sending…" : "Send a heart") }.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 42).background(WatchPalette.violet, in: Capsule()) }.buttonStyle(.plain).disabled(link.sending).accessibilityLabel("Send a heart").accessibilityValue(link.lastSent)
                if !link.snapshot.partnerMoodLabel.isEmpty { Text("(link.snapshot.partnerMoodSymbol) (link.snapshot.partnerName): (link.snapshot.partnerMoodLabel)").font(.system(size: 10, weight: .semibold)).foregroundStyle(WatchPalette.violet).multilineTextAlignment(.center) }
                if !link.snapshot.partnerStatus.isEmpty { Text(link.snapshot.partnerStatus).font(.system(size: 10)).foregroundStyle(WatchPalette.muted).multilineTextAlignment(.center) }
                if !link.snapshot.pinnedNoteText.isEmpty { Text("“(link.snapshot.pinnedNoteText)”").font(.system(size: 11, design: .serif)).multilineTextAlignment(.center).lineLimit(4).frame(maxWidth: .infinity).padding(9).background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 14)) } else if let quote = link.snapshot.quotes.first, !quote.isEmpty { Text("“(quote)”").font(.system(size: 11, design: .serif)).multilineTextAlignment(.center).lineLimit(4).frame(maxWidth: .infinity).padding(9).background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 14)) }
                if !link.lastSent.isEmpty { Text(link.lastSent).font(.system(size: 10)).foregroundStyle(WatchPalette.muted).multilineTextAlignment(.center) }
                if !link.lastUpdated.isEmpty { Text(link.lastUpdated).font(.system(size: 8)).foregroundStyle(WatchPalette.muted) }
            }.padding(.horizontal, 4).padding(.vertical, 6)
        }.onAppear { link.activate() }.onChange(of: phase) { _ in link.activate() }.preferredColorScheme(.light)
    }
    private func stat(_ value: String, _ label: String, _ tint: Color) -> some View { VStack(spacing: 1) { Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(tint); Text(label.uppercased()).font(.system(size: 8, weight: .semibold)).foregroundStyle(WatchPalette.muted) }.frame(maxWidth: .infinity).padding(.vertical, 7).background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 14)) }
}

private enum WatchPalette { static let violet = Color(red: 0.42, green: 0.36, blue: 0.91); static let pink = Color(red: 0.80, green: 0.31, blue: 0.55); static let muted = Color(red: 0.39, green: 0.44, blue: 0.55); static let card = Color.white }
