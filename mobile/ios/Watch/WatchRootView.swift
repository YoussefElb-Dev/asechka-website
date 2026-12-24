import SwiftUI

struct WatchRootView: View {
    @StateObject private var link = WatchLink.shared
    @Environment(\.scenePhase) private var phase

    private var streak: SharedHeartStreak {
        SharedHeartStreak.calculate(link.snapshot.ledger, today: link.snapshot.day.isEmpty ? SharedHeartStreak.day() : link.snapshot.day)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("asechka.")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchPalette.violet)

                HStack(spacing: 16) {
                    stat("\(link.snapshot.asnat)", "Asnat", WatchPalette.violet)
                    stat("\(link.snapshot.youssef)", "Youssef", WatchPalette.pink)
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 2) {
                    Text("\(streak.days)")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .foregroundStyle(WatchPalette.violet)
                    Text(streak.todayComplete ? "days together · today covered ♡" : "days together · send a heart")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 16))

                if let quote = link.snapshot.quotes.first, !quote.isEmpty {
                    Text("“\(quote)”")
                        .font(.system(size: 13, design: .serif))
                        .multilineTextAlignment(.center)
                        .lineLimit(5)
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 16))
                }

                if !link.snapshot.partnerStatus.isEmpty {
                    Text(link.snapshot.partnerStatus)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button {
                    Task { await link.sendHeart() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: link.sending ? "heart.circle" : "heart.fill")
                        Text(link.sending ? "Sending…" : "Send a heart")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.violet)
                .disabled(link.sending)

                if !link.lastSent.isEmpty {
                    Text(link.lastSent)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
        .onAppear { link.activate() }
        .onChange(of: phase) { _ in
            link.activate()
        }
    }

    private func stat(_ value: String, _ label: String, _ tint: Color) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
            Text(label.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

private enum WatchPalette {
    static let violet = Color(red: 0.42, green: 0.36, blue: 0.91)
    static let pink = Color(red: 0.80, green: 0.31, blue: 0.55)
    static let card = Color.white.opacity(0.10)
}
