import SwiftUI

struct WatchRootView: View {
    @StateObject private var link = WatchLink.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var pulse = false

    var body: some View {
        ScrollView {
            VStack(spacing: 9) {
                HStack {
                    Text("asechka.").font(.headline).foregroundStyle(WatchPalette.lavender)
                    Spacer()
                    Button { Task { await link.refresh() } } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 40, height: 40).background(WatchPalette.card, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(link.refreshing || link.sending)
                    .accessibilityLabel("Refresh watch data")
                }
                if let value = link.snapshot {
                    heartButton(value)
                    if !link.lastSent.isEmpty {
                        Text(link.lastSent).font(.footnote).foregroundStyle(WatchPalette.pink)
                    }
                    summary(value)
                    if !dimmed { keepsake(value).privacySensitive() }
                    Text(link.refreshing ? "Refreshing…" : link.linkState).font(.caption2)
                    Text(value.saved, style: .relative).font(.caption2).foregroundStyle(.secondary)
                        .accessibilityLabel("Last updated").accessibilityValue(Text(value.saved, style: .relative))
                } else {
                    Image(systemName: "iphone.and.arrow.forward").font(.title2).foregroundStyle(WatchPalette.pink)
                    Text(link.linkState).font(.body)
                    Text("Unlock the app and choose your profile, then tap refresh here.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 4)
            .padding(.bottom, 10)
        }
        .onAppear { link.activate() }
        .onChange(of: phase) { newPhase in
            if newPhase == .active { link.activate() }
        }
    }

    private func heartButton(_ value: WatchSnapshot) -> some View {
        let title = link.sending ? "Sending…" : (link.pendingID == nil ? "Send a heart" : "Retry heart")
        return Button {
            Task { await link.sendHeart() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(Color(red: 186/255, green: 112/255, blue: 160/255))
                    .scaleEffect(pulse && !reduceMotion ? 1.2 : 1)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(WatchPalette.ink)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(LinearGradient(colors: [.white, WatchPalette.pearl], startPoint: .top, endPoint: .bottom), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(link.sending || link.refreshing)
        .accessibilityLabel("\(title) to \(value.partner)")
        .accessibilityValue(link.lastSent)
        .onChange(of: link.sending) { sending in
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.18)) { pulse = sending }
        }
    }

    private func summary(_ value: WatchSnapshot) -> some View {
        VStack(spacing: 7) {
            Text(value.day == WatchSnapshot.easternDay(Date()) ? "Today · ET" : value.day + " · ET")
                .font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                stat(value.mine, "You", WatchPalette.lavender)
                stat(value.theirs, value.partner, WatchPalette.pink)
            }
            Label("\(value.days) day streak", systemImage: "flame.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(WatchPalette.lavender)
            Text(value.todayComplete ? "Day covered ♡" : "Heart still needed").font(.footnote)
            Text(value.lives == 1 ? "1 shared life" : "\(value.lives) shared lives").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func keepsake(_ value: WatchSnapshot) -> some View {
        if !value.partnerVibe.isEmpty { Text(value.partnerVibe).font(.footnote).foregroundStyle(WatchPalette.pink) }
        if !value.partnerStatus.isEmpty { Text(value.partnerStatus).font(.footnote) }
        let line = value.pinnedNote.isEmpty ? value.quote : value.pinnedNote
        if !line.isEmpty {
            VStack(spacing: 4) {
                Text(value.pinnedNote.isEmpty ? "Our words" : "Love Jar").font(.caption2).foregroundStyle(WatchPalette.lavender)
                Text("“\(line)”").font(.system(.footnote, design: .serif)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(9).frame(maxWidth: .infinity).background(WatchPalette.card, in: RoundedRectangle(cornerRadius: 15))
        }
    }

    private func stat(_ count: Int, _ name: String, _ tint: Color) -> some View {
        VStack(spacing: 1) {
            Text(count.formatted()).font(.system(.title3, design: .rounded).bold())
                .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.55)
            Text(name).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(count) hearts")
    }
}

private enum WatchPalette {
    static let ink = Color(red: 38/255, green: 52/255, blue: 81/255)
    static let pearl = Color(red: 0.93, green: 0.92, blue: 1)
    static let lavender = Color(red: 0.78, green: 0.73, blue: 1)
    static let pink = Color(red: 1, green: 0.71, blue: 0.84)
    static let card = Color(red: 0.13, green: 0.12, blue: 0.20)
}
