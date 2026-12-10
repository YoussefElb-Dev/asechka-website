import SwiftUI
import AVFoundation

@MainActor final class VoiceNoteAudioController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var recording = false
    @Published var elapsedSec = 0
    @Published var playingId: String? = nil
    @Published var busy = false
    @Published var statusText = ""

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var recordUrl: URL?
    private var timerTask: Task<Void, Never>?
    private var startedAt = Date()

    func startRecording(onAutoStop: @escaping (Data, Int) -> Void) {
        guard !recording, !busy else { return }
        statusText = ""
        let handlePermission: (Bool) -> Void = { granted in
            Task { @MainActor in
                guard granted else {
                    self.statusText = "Allow microphone access in Settings to record voice notes."
                    return
                }
                self.beginCapture(onAutoStop: onAutoStop)
            }
        }
        if #available(iOS 17.0, *) {
            AVAudioApplication.requestRecordPermission(completionHandler: handlePermission)
        } else {
            AVAudioSession.sharedInstance().requestRecordPermission(handlePermission)
        }
    }

    private func beginCapture(onAutoStop: @escaping (Data, Int) -> Void) {
        stopPlayback()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-" + UUID().uuidString + ".m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 24_000,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ]
            let rec = try AVAudioRecorder(url: url, settings: settings)
            rec.prepareToRecord()
            guard rec.record() else {
                statusText = "Couldn’t start the microphone right now."
                return
            }
            recorder = rec
            recordUrl = url
            startedAt = Date()
            elapsedSec = 0
            recording = true
            statusText = "Recording…"
            timerTask?.cancel()
            timerTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard let self, self.recording else { break }
                    let sec = min(60, Int(Date().timeIntervalSince(self.startedAt)))
                    if sec != self.elapsedSec { self.elapsedSec = sec }
                    if sec >= 60 {
                        if let result = self.stopRecording() {
                            onAutoStop(result.0, result.1)
                        }
                        break
                    }
                }
            }
        } catch {
            statusText = "Microphone error: \(error.localizedDescription)"
        }
    }

    func stopRecording() -> (Data, Int)? {
        timerTask?.cancel()
        timerTask = nil
        guard recording else { return nil }
        recording = false
        recorder?.stop()
        recorder = nil
        let sec = max(1, min(60, Int(round(Date().timeIntervalSince(startedAt)))))
        defer {
            if let url = recordUrl { try? FileManager.default.removeItem(at: url) }
            recordUrl = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        guard let url = recordUrl, let data = try? Data(contentsOf: url), data.count >= 64 else {
            statusText = "Recording was too short — try again."
            return nil
        }
        if data.count > 300_000 {
            statusText = "Voice note exceeded 300 KB — try a slightly shorter clip."
            return nil
        }
        statusText = ""
        return (data, sec)
    }

    func togglePlay(_ note: VoiceNote, store: UniverseStore) {
        if playingId == note.id {
            stopPlayback()
            return
        }
        stopPlayback()
        busy = true
        statusText = "Loading voice note…"
        Task {
            defer { busy = false }
            guard let data = await store.voiceAudio(id: note.id) else {
                statusText = "Couldn’t load this voice note right now."
                return
            }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default)
                try session.setActive(true)
                let p = try AVAudioPlayer(data: data)
                p.delegate = self
                p.prepareToPlay()
                guard p.play() else {
                    statusText = "Couldn’t play this audio format."
                    return
                }
                player = p
                playingId = note.id
                statusText = ""
                if note.to == store.actor && note.listenedBy?[store.actor] == nil {
                    try? store.markVoiceNoteListened(note.id)
                }
            } catch {
                statusText = "Couldn’t play voice note."
            }
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        playingId = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.playingId = nil
            self.player = nil
        }
    }
}

struct VoiceNotesSection: View {
    @EnvironmentObject private var universe: UniverseStore
    @StateObject private var audio = VoiceNoteAudioController()
    @State private var caption = ""

    private func sendRecorded(_ data: Data, _ sec: Int) {
        do {
            try universe.sendVoiceNote(audioData: data, durationSec: sec, caption: caption, mime: "audio/mp4")
            caption = ""
            Touch.tap(true)
            universe.showToast("Voice note sent ♡")
        } catch {
            universe.error = error.localizedDescription
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Voice Notes (up to 60s)", systemImage: "waveform").font(.headline).foregroundColor(Palette.ink)
                Spacer()
                Text(String(format: "%d:%02d / 1:00", audio.elapsedSec / 60, audio.elapsedSec % 60))
                    .font(.caption.monospacedDigit()).foregroundColor(audio.recording ? .red : Palette.muted)
            }
            TextField("Optional little title (e.g. Goodnight message)…", text: $caption)
                .textFieldStyle(.roundedBorder)
                .onChange(of: caption) { if $0.count > 120 { caption = String($0.prefix(120)) } }
            Button {
                Touch.tap(true)
                if audio.recording {
                    if let result = audio.stopRecording() {
                        sendRecorded(result.0, result.1)
                    }
                } else {
                    audio.startRecording { data, sec in
                        sendRecorded(data, sec)
                    }
                }
            } label: {
                Label(audio.recording ? "Stop & send voice note" : "Record voice note", systemImage: audio.recording ? "stop.circle.fill" : "mic.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(audio.recording ? Color.red.opacity(0.88) : Palette.purple, in: Capsule())
                    .foregroundColor(.white)
            }
            if !audio.statusText.isEmpty {
                Text(audio.statusText).font(.caption).foregroundColor(Palette.purple)
            }
            let notes = Array(universe.voiceNotes.reversed())
            if notes.isEmpty {
                Text("Record a quick 15–60s voice message for \(universe.partner). Encrypted & synced privately. ♡")
                    .font(.caption).foregroundColor(Palette.muted)
            } else {
                ForEach(notes) { note in
                    let listened = note.listenedBy?[note.to] != nil
                    let isPlaying = audio.playingId == note.id
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("🎙️ \(Post.name(note.from)) → \(Post.name(note.to)) · \(note.durationSec)s")
                                .font(.caption.weight(.semibold)).foregroundColor(Palette.purple)
                            Spacer()
                            Text(listened ? "Listened ♡" : (note.to == universe.actor ? "New ✨" : "Sent"))
                                .font(.caption2.weight(.semibold)).foregroundColor(Palette.muted)
                        }
                        if let cap = note.caption, !cap.isEmpty {
                            Text(cap).font(.subheadline).foregroundColor(Palette.ink)
                        }
                        HStack(spacing: 10) {
                            Button {
                                Touch.tap()
                                audio.togglePlay(note, store: universe)
                            } label: {
                                Label(isPlaying ? "Stop" : "Play", systemImage: isPlaying ? "stop.fill" : "play.fill")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(Palette.lavender, in: Capsule())
                                    .foregroundColor(Palette.purple)
                            }
                            Spacer()
                            Button("Remove", role: .destructive) {
                                do { try universe.removeVoiceNote(note.id); Touch.tap() }
                                catch { universe.error = error.localizedDescription }
                            }.font(.caption)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.background, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .card()
        .onDisappear {
            _ = audio.stopRecording()
            audio.stopPlayback()
        }
    }
}
