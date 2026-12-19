import SwiftUI

// Keep feedback inside its control; it cannot cover a sheet, keyboard, or navigation.
struct HeartSendButton: View {
    @EnvironmentObject private var universe: UniverseStore
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("motion-paused") private var paused = false
    @State private var taps = 0
    @State private var highlighted = false
    var body: some View {
        Button {
            do {
                try universe.sendHeart()
                taps += 1
                highlighted = true
                Touch.tap()
            } catch { universe.error = error.localizedDescription }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: highlighted ? "heart.fill" : "heart")
                    .foregroundColor(Palette.violet)
                    .scaleEffect(highlighted && !paused && !reduced ? 1.18 : 1)
                    .animation(reduced || paused ? nil : .easeOut(duration:0.16), value: highlighted)
                Text("Send a heart").foregroundColor(Palette.ink)
            }
            .font(.body.weight(.semibold))
            .frame(maxWidth:.infinity,minHeight:48)
            .background(Palette.surface,in:Capsule())
            .overlay(Capsule().stroke(Palette.purple.opacity(0.35)))
        }
        .accessibilityLabel("Send a heart to \(universe.partner)")
        .accessibilityValue(universe.message)
        .task(id:taps) {
            guard taps > 0 else { return }
            do { try await Task.sleep(for:.milliseconds(380)) } catch { return }
            highlighted = false
        }
    }
}
