import Foundation
import UIKit
import ImageIO
import WidgetKit
import WatchConnectivity

@MainActor enum WidgetBridge {
    static var extensionPresent: Bool {
        guard let folder = Bundle.main.builtInPlugInsURL, let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return false }
        return urls.contains { url in
            guard url.pathExtension == "appex", let bundle = Bundle(url: url), let extensionInfo = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any] else { return false }
            return extensionInfo["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
        }
    }
    static var sharedDataAvailable: Bool { WidgetSnapshot.storageURL != nil }
    static func refresh(_ store: UniverseStore) { save(store, forceReload: true); WidgetCenter.shared.reloadAllTimelines(); pushToWatch(store) }

    /// Keeps the watch companion current: the snapshot, plus the signed widget token so the
    /// watch can send a quick heart on its own.
    private static var watchSession: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    private static func pushToWatch(_ store: UniverseStore) {
        guard let session = watchSession, session.activationState == .activated else { return }
        var payload: [String: Any] = [:]
        if let data = try? JSONEncoder().encode(makeSnapshot(from: store)) {
            payload["snapshot"] = data
        }
        if let token = WidgetSnapshot.loadWidgetToken(), !token.isEmpty {
            payload["token"] = token
        }
        guard !payload.isEmpty else { return }
        try? session.updateApplicationContext(payload)
    }
    private static var previous: Data?
    private static var lastReload = Date.distantPast
    private static var reload: Task<Void, Never>?
    private static var lastSyncedActor = ""
    private static var syncedLocalStyleForActor = ""
    private static var syncInFlight = false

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
        let style = WidgetSnapshot.loadStyleConfig()
        let hasLocalBg = WidgetSnapshot.hasCustomBackground(for: nil) || (0..<10).contains { WidgetSnapshot.hasCustomBackground(for: $0) }
        let needsStyleUpload = hasLocalBg && syncedLocalStyleForActor != activeActor && (style.remoteRevision == 0 || style.remoteActor != activeActor)
        if activeActor != lastSyncedActor || needsStyleUpload {
            if !syncInFlight {
                Task { _ = await syncAllLocalStylesToServer(store: store, force: needsStyleUpload) }
            }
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
        WidgetSnapshot.clearWidgetToken()
        previous = nil
        lastSyncedActor = ""
        syncedLocalStyleForActor = ""
        syncInFlight = false
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Downscale selected widget background to a crisp standard-sRGB WidgetKit & edge-sync safe JPEG (<= 800px, <= 180 KB).
    nonisolated static func prepareBackgroundPhoto(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 800,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else {
            throw ServerError(message: "This picture couldn’t be prepared. Try another photo.", status: 400)
        }
        let img = UIImage(cgImage: cgImage)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let rendered = UIGraphicsImageRenderer(size: img.size, format: format).image { ctx in
            ctx.cgContext.interpolationQuality = .high
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: img.size))
            img.draw(in: CGRect(origin: .zero, size: img.size))
        }
        for q in [0.86, 0.78, 0.70, 0.60, 0.48, 0.36] {
            if let jpeg = rendered.jpegData(compressionQuality: q), jpeg.count <= 180_000 {
                return jpeg
            }
        }
        if let jpeg = rendered.jpegData(compressionQuality: 0.28) { return jpeg }
        throw ServerError(message: "This picture couldn’t be prepared. Try another photo.", status: 400)
    }

    private static func normalizedUploadImage(_ raw: Data?, for target: Int?) -> Data? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.count <= 180_000 && raw.count >= 20 && raw[raw.startIndex] == 0xFF && raw[raw.index(after: raw.startIndex)] == 0xD8 {
            return raw
        }
        if let prepared = try? prepareBackgroundPhoto(raw) {
            _ = WidgetSnapshot.saveBackgroundImage(prepared, for: target)
            return prepared
        }
        return raw
    }

    /// Syncs widget background photo, framing, and tint to the private edge store so Home Screen widgets
    /// always receive customizations even on sideloaded builds without shared App Groups.
    private static func syncStyleToServer(
        store: UniverseStore,
        target: Int?,
        includeTarget: Bool,
        clear: Bool = false,
        touchActorOnly: Bool = false,
        imageData: Data? = nil,
        frame: WidgetPhotoFrame? = nil,
        dim: Double? = nil
    ) async -> String? {
        guard store.unlocked else { return "Unlock Asechka first to sync widgets." }
        let activeActor = store.actor.isEmpty ? "asnat" : store.actor
        var payload: [String: Any] = [
            "action": "setWidgetStyle",
            "actor": activeActor
        ]
        if touchActorOnly {
            payload["touchActorOnly"] = true
        } else {
            if let dim { payload["dim"] = dim }
            if includeTarget {
                payload["target"] = WidgetSnapshot.frameKey(for: target)
                if clear {
                    payload["clear"] = true
                } else {
                    if let normalized = normalizedUploadImage(imageData, for: target) {
                        payload["imageBase64"] = normalized.base64EncodedString()
                    }
                    if let frame {
                        let c = frame.clamped
                        payload["frame"] = ["scale": c.scale, "offsetX": c.offsetX, "offsetY": c.offsetY]
                    }
                }
            }
        }
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return "Could not encode widget style." }
        do {
            let resp = try await store.request("/api/together", body: body)
            if let json = (try? JSONSerialization.jsonObject(with: resp)) as? [String: Any] {
                if let token = json["widgetToken"] as? String, !token.isEmpty {
                    WidgetSnapshot.saveWidgetToken(token)
                }
                if let ws = json["widgetStyle"] as? [String: Any],
                   let rev = ws["revision"] as? Int {
                    var local = WidgetSnapshot.loadStyleConfig()
                    local.remoteRevision = max(local.remoteRevision, rev)
                    local.remoteActor = activeActor
                    WidgetSnapshot.saveStyleConfig(local)
                }
            }
            lastSyncedActor = activeActor
            if !touchActorOnly { syncedLocalStyleForActor = activeActor }
            WidgetCenter.shared.reloadAllTimelines()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Uploads any existing local background photos (including photos picked in earlier app versions)
    /// so Home Screen widgets always receive them on sideloaded installs.
    @discardableResult
    static func syncAllLocalStylesToServer(store: UniverseStore, force: Bool = false) async -> String? {
        guard store.unlocked else { return nil }
        if syncInFlight && !force { return nil }
        syncInFlight = true
        defer { syncInFlight = false }
        let activeActor = store.actor.isEmpty ? "asnat" : store.actor
        let style = WidgetSnapshot.loadStyleConfig()
        var targets: [Int?] = []
        if WidgetSnapshot.hasCustomBackground(for: nil) { targets.append(nil) }
        for k in 0..<10 where WidgetSnapshot.hasCustomBackground(for: k) { targets.append(k) }
        if targets.isEmpty {
            if force || activeActor != lastSyncedActor {
                return await syncStyleToServer(store: store, target: nil, includeTarget: false, touchActorOnly: true)
            }
            return nil
        }
        if !force && style.remoteRevision > 0 && style.remoteActor == activeActor && syncedLocalStyleForActor == activeActor {
            if activeActor != lastSyncedActor {
                return await syncStyleToServer(store: store, target: nil, includeTarget: false, touchActorOnly: true)
            }
            return nil
        }
        var firstError: String? = nil
        for target in targets {
            let data = WidgetSnapshot.loadExactBackgroundData(for: target)
            let frame = WidgetSnapshot.exactPhotoFrame(for: target)
            if let err = await syncStyleToServer(
                store: store,
                target: target,
                includeTarget: true,
                clear: false,
                imageData: data,
                frame: frame,
                dim: style.dim
            ), firstError == nil {
                firstError = err
            }
        }
        if firstError == nil {
            syncedLocalStyleForActor = activeActor
            WidgetCenter.shared.reloadAllTimelines()
        }
        return firstError
    }

    @discardableResult
    static func setBackgroundImage(_ rawData: Data?, for kind: Int?, store: UniverseStore) async -> String? {
        _ = WidgetSnapshot.saveBackgroundImage(rawData, for: kind)
        let style = WidgetSnapshot.loadStyleConfig()
        previous = nil
        refresh(store)
        return await syncStyleToServer(
            store: store,
            target: kind,
            includeTarget: true,
            clear: rawData == nil || rawData?.isEmpty == true,
            imageData: rawData,
            frame: WidgetPhotoFrame(),
            dim: style.dim
        )
    }

    @discardableResult
    static func setBackgroundFrame(_ frame: WidgetPhotoFrame, dim: Double? = nil, for kind: Int?, store: UniverseStore) async -> String? {
        var style = WidgetSnapshot.loadStyleConfig()
        style.frames[WidgetSnapshot.frameKey(for: kind)] = frame.clamped
        if let dim { style.dim = dim }
        style.revision += 1
        let savedStyle = WidgetSnapshot.saveStyleConfig(style)
        let existingImage = WidgetSnapshot.loadExactBackgroundData(for: kind)
        previous = nil
        refresh(store)
        return await syncStyleToServer(
            store: store,
            target: kind,
            includeTarget: true,
            clear: false,
            imageData: existingImage,
            frame: frame,
            dim: savedStyle.dim
        )
    }

    @discardableResult
    static func setBackgroundDim(_ dim: Double, store: UniverseStore) async -> String? {
        var style = WidgetSnapshot.loadStyleConfig()
        style.dim = dim
        style.revision += 1
        WidgetSnapshot.saveStyleConfig(style)
        previous = nil
        refresh(store)
        return await syncStyleToServer(
            store: store,
            target: nil,
            includeTarget: false,
            dim: dim
        )
    }
}
