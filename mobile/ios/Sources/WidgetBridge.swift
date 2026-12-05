import Foundation
import UIKit
import ImageIO
import WidgetKit

@MainActor enum WidgetBridge {
    static var extensionPresent: Bool {
        guard let folder = Bundle.main.builtInPlugInsURL, let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return false }
        return urls.contains { url in
            guard url.pathExtension == "appex", let bundle = Bundle(url: url), let extensionInfo = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any] else { return false }
            return extensionInfo["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
        }
    }
    static var sharedDataAvailable: Bool { WidgetSnapshot.storageURL != nil }
    static func refresh(_ store: UniverseStore) { save(store, forceReload: true); WidgetCenter.shared.reloadAllTimelines() }
    private static var previous: Data?
    private static var lastReload = Date.distantPast
    private static var reload: Task<Void, Never>?
    private static var lastSyncedActor = ""

    static func makeSnapshot(from store: UniverseStore) -> WidgetSnapshot {
        var value = WidgetSnapshot()
        value.actor = store.actor
        value.quotes = store.memories.quotes.compactMap(\.text)
        value.asnat = store.heartDays.values.reduce(0) { $0 + ($1["asechka"] ?? 0) }
        value.youssef = store.heartDays.values.reduce(0) { $0 + ($1["me"] ?? 0) }
        value.day = HeartLedger.day()
        value.todayAsnat = store.heartDays[value.day]?["asechka"] ?? 0
        value.todayYoussef = store.heartDays[value.day]?["me"] ?? 0
        value.ledger = store.heartDays
        value.policyStarted = store.heartStreakPolicy["startedOn"] as? String ?? "2026-10-12"
        value.policySeed = store.heartStreakPolicy["seededThrough"] as? String ?? "2026-11-30"
        value.seedDays = store.heartStreakPolicy["seedDays"] as? Int ?? 50
        value.lastAsnat = store.hearts["asechka"] ?? ""
        value.lastYoussef = store.hearts["me"] ?? ""
        let streak = store.sharedHeartStreak()
        value.days = streak.days; value.lives = streak.lives; value.todayComplete = streak.todayComplete
        let sinceDict = store.keepsakes["since"] as? [String: Any]
        value.since = BookDates.instant(sinceDict?["startedAt"] as? String ?? "")?.timeIntervalSince1970 ?? 1792184460
        let talking = (sinceDict?["startedTalkingAt"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        value.startedTalkingAt = talking.isEmpty ? "2026-09-27" : talking

        // Strictly surface the OTHER person's mood and status note on widgets.
        let otherKey = store.actor == "asnat" ? "me" : "asechka"
        value.ownName = store.name
        value.partnerName = store.partner
        if let vibe = store.heartVibes[otherKey], (!vibe.vibe.isEmpty || !vibe.label.isEmpty) {
            let fresh = BookDates.instant(vibe.sentAt).map { Date().timeIntervalSince($0) <= 24 * 3600 } ?? true
            if fresh {
                let sym = WidgetPresentation.formatMoodSymbol(vibe.vibe, fallback: vibe.symbol)
                let lbl = WidgetPresentation.formatMoodLabel(vibe.vibe, fallback: vibe.label)
                value.partnerMoodId = vibe.vibe
                value.partnerMoodSymbol = lbl.isEmpty ? "" : sym
                value.partnerMoodLabel = lbl
                value.partnerMoodSentAt = vibe.sentAt
                value.partnerVibe = lbl.isEmpty ? "" : "\(sym) \(store.partner) · \(lbl)"
            }
        }
        if let note = store.statusNotes[otherKey], !note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let fresh = BookDates.instant(note.sentAt).map { Date().timeIntervalSince($0) <= 24 * 3600 } ?? true
            if fresh { value.partnerStatus = "💬 \(store.partner): “\(note.text.trimmingCharacters(in: .whitespacesAndNewlines))”" }
        }
        if let pinned = store.pinnedNote {
            let txt = (pinned.text ?? pinned.preview).trimmingCharacters(in: .whitespacesAndNewlines)
            if !txt.isEmpty {
                value.pinnedNoteText = txt
                value.pinnedNoteAuthor = pinned.from
                value.pinnedNoteAt = pinned.createdAt
            }
        }
        if let song = store.momentSong, !song.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            value.songTitle = song.title
            value.songArtist = song.artist
            value.songNote = song.note ?? ""
            value.songActor = song.actor ?? ""
        }
        let style = WidgetSnapshot.loadStyleConfig()
        value.backgroundDim = style.dim
        value.backgroundRevision = style.revision
        return value
    }

    static func save(_ store: UniverseStore, forceReload: Bool = false) {
        guard store.unlocked else { return }
        let activeActor = store.actor.isEmpty ? "asnat" : store.actor
        if activeActor != lastSyncedActor {
            lastSyncedActor = activeActor
            syncActiveActorToServer(store: store, actor: activeActor)
        }
        var value = makeSnapshot(from: store)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        guard let comparison = try? encoder.encode(value), forceReload || comparison != previous else { return }
        previous = comparison
        value.saved = Date().timeIntervalSince1970
        WidgetSnapshot.saveLocalCache(value)
        if let url = WidgetSnapshot.storageURL, let data = try? encoder.encode(value) { try? data.write(to: url, options: .atomic) }
        if forceReload || Date().timeIntervalSince(lastReload) >= 30 {
            lastReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
        } else if reload == nil {
            reload = Task {
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { return }
                lastReload = Date()
                WidgetCenter.shared.reloadAllTimelines()
                reload = nil
            }
        }
    }

    static func clear() {
        reload?.cancel(); reload = nil
        if let url = WidgetSnapshot.storageURL { try? FileManager.default.removeItem(at: url) }
        previous = nil
        lastSyncedActor = ""
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func syncActiveActorToServer(store: UniverseStore, actor: String) {
        let payload: [String: Any] = [
            "action": "setWidgetStyle",
            "actor": actor,
            "touchActorOnly": true
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        Task {
            do {
                _ = try await store.request("/api/together", body: body)
                WidgetCenter.shared.reloadAllTimelines()
            } catch {}
        }
    }

    /// Downscale selected widget background to a WidgetKit & edge-sync safe size (<= 640px, <= 120 KB JPEG).
    nonisolated static func prepareBackgroundPhoto(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 640,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else {
            throw ServerError(message: "This picture couldn’t be prepared. Try another photo.", status: 400)
        }
        let img = UIImage(cgImage: cgImage)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: img.size, format: format).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: img.size))
            img.draw(in: CGRect(origin: .zero, size: img.size))
        }
        for q in [0.76, 0.64, 0.52, 0.42] {
            if let jpeg = rendered.jpegData(compressionQuality: q), jpeg.count <= 120_000 {
                return jpeg
            }
        }
        if let jpeg = rendered.jpegData(compressionQuality: 0.35) { return jpeg }
        throw ServerError(message: "This picture couldn’t be prepared. Try another photo.", status: 400)
    }

    /// Syncs widget background photo, framing, and tint to the private edge store so Home Screen widgets
    /// always receive customizations even on sideloaded builds without shared App Groups.
    private static func syncStyleToServer(
        store: UniverseStore,
        target: Int?,
        includeTarget: Bool,
        clear: Bool = false,
        imageData: Data? = nil,
        frame: WidgetPhotoFrame? = nil,
        dim: Double? = nil
    ) {
        guard store.unlocked else { return }
        var payload: [String: Any] = [
            "action": "setWidgetStyle",
            "actor": store.actor.isEmpty ? "asnat" : store.actor
        ]
        if let dim { payload["dim"] = dim }
        if includeTarget {
            payload["target"] = WidgetSnapshot.frameKey(for: target)
            if clear {
                payload["clear"] = true
            } else {
                if let imageData, !imageData.isEmpty {
                    payload["imageBase64"] = imageData.base64EncodedString()
                }
                if let frame {
                    let c = frame.clamped
                    payload["frame"] = ["scale": c.scale, "offsetX": c.offsetX, "offsetY": c.offsetY]
                }
            }
        }
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        Task {
            do {
                let resp = try await store.request("/api/together", body: body)
                if let json = (try? JSONSerialization.jsonObject(with: resp)) as? [String: Any],
                   let ws = json["widgetStyle"] as? [String: Any],
                   let rev = ws["revision"] as? Int {
                    var local = WidgetSnapshot.loadStyleConfig()
                    local.remoteRevision = max(local.remoteRevision, rev)
                    WidgetSnapshot.saveStyleConfig(local)
                }
                WidgetCenter.shared.reloadAllTimelines()
            } catch {
                // Local & App Group copies remain active; next change or refresh retries.
            }
        }
    }

    static func setBackgroundImage(_ rawData: Data?, for kind: Int?, store: UniverseStore) {
        _ = WidgetSnapshot.saveBackgroundImage(rawData, for: kind)
        let style = WidgetSnapshot.loadStyleConfig()
        previous = nil
        refresh(store)
        syncStyleToServer(
            store: store,
            target: kind,
            includeTarget: true,
            clear: rawData == nil || rawData?.isEmpty == true,
            imageData: rawData,
            frame: WidgetPhotoFrame(),
            dim: style.dim
        )
    }

    static func setBackgroundFrame(_ frame: WidgetPhotoFrame, dim: Double? = nil, for kind: Int?, store: UniverseStore) {
        var style = WidgetSnapshot.loadStyleConfig()
        style.frames[WidgetSnapshot.frameKey(for: kind)] = frame.clamped
        if let dim { style.dim = dim }
        style.revision += 1
        let savedStyle = WidgetSnapshot.saveStyleConfig(style)
        previous = nil
        refresh(store)
        syncStyleToServer(
            store: store,
            target: kind,
            includeTarget: true,
            clear: false,
            imageData: nil,
            frame: frame,
            dim: savedStyle.dim
        )
    }

    static func setBackgroundDim(_ dim: Double, store: UniverseStore) {
        var style = WidgetSnapshot.loadStyleConfig()
        style.dim = dim
        style.revision += 1
        WidgetSnapshot.saveStyleConfig(style)
        previous = nil
        refresh(store)
        syncStyleToServer(
            store: store,
            target: nil,
            includeTarget: false,
            dim: dim
        )
    }
}
