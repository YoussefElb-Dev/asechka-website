import AppIntents
import SwiftUI
import UIKit
import WidgetKit

enum WidgetViewerProfile: String, AppEnum {
    case auto
    case asnat
    case youssef

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Signed in as" }
    static var caseDisplayRepresentations: [WidgetViewerProfile: DisplayRepresentation] {
        [
            .auto: "Automatic (from app)",
            .asnat: "Asnat (shows Youssef’s mood)",
            .youssef: "Youssef (shows Asnat’s mood)"
        ]
    }

    var actorCode: String? {
        switch self {
        case .auto: return nil
        case .asnat: return "asnat"
        case .youssef: return "youssef"
        }
    }
}

struct AsechkaWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Widget Profile" }
    static var description: IntentDescription {
        IntentDescription("Choose who is signed in on this iPhone so the widget always shows the other person’s mood and your custom background.")
    }

    @Parameter(title: "Signed in as", default: .auto)
    var viewer: WidgetViewerProfile

    init() {}
}

struct SendQuickHeartIntent: AppIntent {
    static var title: LocalizedStringResource { "Send a little heart" }
    static var description: IntentDescription {
        IntentDescription("Sends one quick heart right from your Home Screen widget.")
    }

    init() {}

    func perform() async throws -> some IntentResult {
        guard let token = WidgetSnapshot.loadWidgetToken(), !token.isEmpty else {
            return .result()
        }
        guard let url = URL(string: "https://asechka-website.youssef-elboraei-2010.workers.dev/api/together") else {
            return .result()
        }
        let payload: [String: Any] = [
            "action": "sendHeart",
            "count": 1,
            "operationId": UUID().uuidString.lowercased()
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return .result()
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("1", forHTTPHeaderField: "X-Asechka-Together")
        req.setValue(token, forHTTPHeaderField: "X-Asechka-Widget-Token")
        req.httpBody = body
        _ = try? await URLSession.shared.data(for: req)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct UniverseEntry: TimelineEntry {
    let date: Date
    let value: WidgetSnapshot
    var backgroundData: Data? = nil
    var photoFrame: WidgetPhotoFrame = WidgetPhotoFrame()
}

struct UniverseProvider: AppIntentTimelineProvider {
    typealias Entry = UniverseEntry
    typealias Intent = AsechkaWidgetIntent
    let kind: Int
    init(kind: Int = 0) { self.kind = kind }

    func placeholder(in context: Context) -> UniverseEntry { UniverseEntry(date: Date(), value: .preview) }

    func snapshot(for configuration: AsechkaWidgetIntent, in context: Context) async -> UniverseEntry {
        if context.isPreview {
            return UniverseEntry(date: Date(), value: .preview)
        }
        var snap = WidgetSnapshot.load()
        if let forced = configuration.viewer.actorCode, forced != snap.actor {
            snap.actor = forced
            snap.ownName = forced == "asnat" ? "Asnat" : "Youssef"
            snap.partnerName = forced == "asnat" ? "Youssef" : "Asnat"
            snap.partnerMoodId = ""; snap.partnerMoodSymbol = ""; snap.partnerMoodLabel = ""; snap.partnerMoodSentAt = ""; snap.partnerVibe = ""; snap.partnerStatus = ""
        }
        return UniverseEntry(
            date: Date(),
            value: snap,
            backgroundData: WidgetSnapshot.loadBackgroundData(for: kind),
            photoFrame: WidgetSnapshot.photoFrame(for: kind)
        )
    }

    func timeline(for configuration: AsechkaWidgetIntent, in context: Context) async -> Timeline<UniverseEntry> {
        let initial = WidgetSnapshot.load()
        let resolved = await Self.fetchRemoteSnapshot(kind: kind, viewer: configuration.viewer, fallback: initial)
        let snapshot = resolved.snapshot
        let now = Date()
        var dates = (0..<9).map { now.addingTimeInterval(Double($0) * 3600) }
        var eastern = Calendar(identifier: .gregorian)
        eastern.timeZone = TimeZone(identifier: "America/New_York")!
        if let midnight = eastern.date(byAdding: .day, value: 1, to: eastern.startOfDay(for: now)) { dates.append(midnight) }
        dates.append(Date(timeIntervalSince1970: (floor(now.timeIntervalSince1970 / 21600) + 1) * 21600))
        if snapshot.since > 0 {
            let days = max(0, floor((now.timeIntervalSince1970 - snapshot.since) / 86400))
            dates.append(Date(timeIntervalSince1970: snapshot.since + (days + 1) * 86400))
        }
        let entries = Set(dates.filter { $0 >= now && $0 <= now.addingTimeInterval(9 * 3600) }).sorted().map {
            UniverseEntry(date: $0, value: snapshot, backgroundData: resolved.backgroundData, photoFrame: resolved.photoFrame)
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(900)))
    }

    private static func fetchRemoteSnapshot(kind: Int, viewer: WidgetViewerProfile, fallback: WidgetSnapshot) async -> (snapshot: WidgetSnapshot, backgroundData: Data?, photoFrame: WidgetPhotoFrame) {
        let explicitActor = viewer.actorCode
        let actorQuery = explicitActor ?? (fallback.actor == "youssef" ? "youssef" : "asnat")
        let actorKnown = (explicitActor != nil || WidgetSnapshot.storageURL != nil) ? "1" : "0"
        let offlineFallback: () -> (WidgetSnapshot, Data?, WidgetPhotoFrame) = {
            var offline = fallback
            if let forced = explicitActor, forced != offline.actor {
                offline.actor = forced
                offline.ownName = forced == "asnat" ? "Asnat" : "Youssef"
                offline.partnerName = forced == "asnat" ? "Youssef" : "Asnat"
                offline.partnerMoodId = ""; offline.partnerMoodSymbol = ""; offline.partnerMoodLabel = ""; offline.partnerMoodSentAt = ""; offline.partnerVibe = ""; offline.partnerStatus = ""
            }
            return (offline, WidgetSnapshot.loadBackgroundData(for: kind), WidgetSnapshot.photoFrame(for: kind))
        }
        guard let widgetToken = WidgetSnapshot.loadWidgetToken(), !widgetToken.isEmpty else {
            return offlineFallback()
        }
        guard let url = URL(string: "https://asechka-website.youssef-elboraei-2010.workers.dev/api/together?actor=\(actorQuery)&actorKnown=\(actorKnown)") else {
            return offlineFallback()
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(widgetToken, forHTTPHeaderField: "X-Asechka-Widget-Token")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return offlineFallback()
        }
        var updated = fallback
        if let forced = explicitActor {
            updated.actor = forced
        } else if let remoteActor = json["actor"] as? String, remoteActor == "asnat" || remoteActor == "youssef" {
            updated.actor = remoteActor
        } else {
            updated.actor = actorQuery
        }
        if let a = json["asnat"] as? Int { updated.asnat = a }
        if let y = json["youssef"] as? Int { updated.youssef = y }
        if let ta = json["todayAsnat"] as? Int { updated.todayAsnat = ta }
        if let ty = json["todayYoussef"] as? Int { updated.todayYoussef = ty }
        if let la = json["lastAsnat"] as? String, !la.isEmpty { updated.lastAsnat = la }
        if let ly = json["lastYoussef"] as? String, !ly.isEmpty { updated.lastYoussef = ly }
        if let d = json["days"] as? Int { updated.days = d }
        if let l = json["lives"] as? Int { updated.lives = l }
        if let tc = json["todayComplete"] as? Bool { updated.todayComplete = tc }
        if let day = json["day"] as? String, !day.isEmpty { updated.day = day }
        if let rawLedger = json["ledger"] as? [String: [String: Any]] {
            var parsed: [String: [String: Int]] = [:]
            for (k, v) in rawLedger {
                var row: [String: Int] = [:]
                if let m = v["me"] as? Int { row["me"] = m }
                if let a = v["asechka"] as? Int { row["asechka"] = a }
                parsed[k] = row
            }
            if !parsed.isEmpty { updated.ledger = parsed }
        }
        // Strictly read the OTHER person's mood and status note based on the resolved signed-in actor.
        let otherKey = updated.actor == "asnat" ? "me" : "asechka"
        let ownName = updated.actor == "asnat" ? "Asnat" : "Youssef"
        let partnerName = updated.actor == "asnat" ? "Youssef" : "Asnat"
        updated.ownName = ownName
        updated.partnerName = partnerName
        let isoFrac = ISO8601DateFormatter(); isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        let isFresh: (String?) -> Bool = { stamp in
            guard let stamp, !stamp.isEmpty, let dt = isoFrac.date(from: stamp) ?? isoPlain.date(from: stamp) else { return true }
            return Date().timeIntervalSince(dt) <= 24 * 3600
        }
        let vibes = json["heartVibes"] as? [String: Any]
        if let v = vibes?[otherKey] as? [String: Any], isFresh(v["sentAt"] as? String) {
            let rawId = (v["vibe"] as? String) ?? ""
            let sym = WidgetPresentation.formatMoodSymbol(rawId, fallback: (v["symbol"] as? String) ?? "")
            let lbl = WidgetPresentation.formatMoodLabel(rawId, fallback: (v["label"] as? String) ?? "")
            updated.partnerMoodId = rawId
            updated.partnerMoodSymbol = lbl.isEmpty ? "" : sym
            updated.partnerMoodLabel = lbl
            updated.partnerMoodSentAt = (v["sentAt"] as? String) ?? ""
            updated.partnerVibe = lbl.isEmpty ? "" : "\(sym) \(partnerName) · \(lbl)"
        } else {
            updated.partnerMoodId = ""; updated.partnerMoodSymbol = ""; updated.partnerMoodLabel = ""; updated.partnerMoodSentAt = ""; updated.partnerVibe = ""
        }
        let notes = json["statusNotes"] as? [String: Any]
        if let s = notes?[otherKey] as? [String: Any], isFresh(s["sentAt"] as? String) {
            let txt = ((s["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            updated.partnerStatus = txt.isEmpty ? "" : "💬 \(partnerName): “\(txt)”"
        } else {
            updated.partnerStatus = ""
        }
        if let pinned = json["pinnedNote"] as? [String: Any] {
            let txt = ((pinned["text"] as? String) ?? (pinned["preview"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !txt.isEmpty {
                updated.pinnedNoteText = txt
                updated.pinnedNoteAuthor = (pinned["from"] as? String) ?? ""
                updated.pinnedNoteAt = (pinned["createdAt"] as? String) ?? ""
            }
        }
        if updated.since <= 0 { updated.since = 1792184460 }
        if updated.startedTalkingAt.isEmpty { updated.startedTalkingAt = "2026-09-27" }

        let localStyle = WidgetSnapshot.loadStyleConfig()
        var directBgData: Data? = nil
        var directFrame: WidgetPhotoFrame? = nil
        if let ws = json["widgetStyle"] as? [String: Any] {
            let styleActor = (ws["actor"] as? String)?.isEmpty == false ? (ws["actor"] as! String) : updated.actor
            let remoteRev = (ws["revision"] as? Int) ?? ((ws["revision"] as? NSNumber)?.intValue ?? 0)
            let dim = (ws["dim"] as? Double) ?? ((ws["dim"] as? NSNumber)?.doubleValue ?? 0.42)
            let hasAll = (ws["hasAll"] as? Bool) ?? ((ws["hasAll"] as? NSNumber)?.boolValue ?? false)
            let kinds: [Int] = {
                if let arr = ws["kinds"] as? [Int] { return arr }
                if let arr = ws["kinds"] as? [NSNumber] { return arr.map { $0.intValue } }
                if let arr = ws["kinds"] as? [Any] {
                    return arr.compactMap { item in
                        if let n = item as? Int { return n }
                        if let n = item as? NSNumber { return n.intValue }
                        if let s = item as? String { return Int(s) }
                        return nil
                    }
                }
                return []
            }()
            var parsedFrames: [String: WidgetPhotoFrame] = [:]
            if let rawFrames = ws["frames"] as? [String: [String: Any]] {
                for (k, f) in rawFrames {
                    parsedFrames[k] = WidgetPhotoFrame(
                        scale: (f["scale"] as? Double) ?? ((f["scale"] as? NSNumber)?.doubleValue ?? 1.0),
                        offsetX: (f["offsetX"] as? Double) ?? ((f["offsetX"] as? NSNumber)?.doubleValue ?? 0.0),
                        offsetY: (f["offsetY"] as? Double) ?? ((f["offsetY"] as? NSNumber)?.doubleValue ?? 0.0)
                    ).clamped
                }
            }
            let preferredTarget: String? = kinds.contains(kind) ? String(kind) : (hasAll ? "all" : nil)
            let cachedTargetData: Data? = preferredTarget.flatMap { target in
                target == "all" ? WidgetSnapshot.loadExactBackgroundData(for: nil) : Int(target).flatMap { WidgetSnapshot.loadExactBackgroundData(for: $0) }
            }
            let targetMissingLocally = preferredTarget != nil && cachedTargetData == nil
            let needsSync = remoteRev != localStyle.remoteRevision || styleActor != localStyle.remoteActor || targetMissingLocally
            if needsSync {
                var imgs: [String: Data] = [:]
                if let target = preferredTarget,
                   let bgURL = URL(string: "https://asechka-website.youssef-elboraei-2010.workers.dev/api/together?actor=\(styleActor)&actorKnown=1&widgetBg=\(target)&rev=\(remoteRev)") {
                    var bgReq = URLRequest(url: bgURL)
                    bgReq.timeoutInterval = 8
                    bgReq.cachePolicy = .reloadIgnoringLocalCacheData
                    bgReq.setValue(widgetToken, forHTTPHeaderField: "X-Asechka-Widget-Token")
                    if let (bgData, bgResp) = try? await URLSession.shared.data(for: bgReq),
                       !bgData.isEmpty,
                       let bgHttp = bgResp as? HTTPURLResponse,
                       (200..<300).contains(bgHttp.statusCode) {
                        imgs[target] = bgData
                        directBgData = bgData
                    }
                }
                _ = WidgetSnapshot.applyRemoteStyle(
                    actor: styleActor,
                    dim: dim,
                    remoteRevision: (preferredTarget != nil && imgs.isEmpty) ? localStyle.remoteRevision : remoteRev,
                    frames: parsedFrames,
                    hasAll: hasAll,
                    kinds: kinds,
                    downloadedImages: imgs
                )
            } else {
                directBgData = cachedTargetData
            }
            if let target = preferredTarget {
                directFrame = parsedFrames[target] ?? WidgetPhotoFrame()
            }
        } else if (!localStyle.remoteActor.isEmpty && localStyle.remoteActor != updated.actor) || (WidgetSnapshot.storageURL == nil && localStyle.remoteRevision > 0) {
            _ = WidgetSnapshot.applyRemoteStyle(
                actor: updated.actor,
                dim: 0.42,
                remoteRevision: 0,
                frames: [:],
                hasAll: false,
                kinds: [],
                downloadedImages: [:]
            )
        }

        let style = WidgetSnapshot.loadStyleConfig()
        updated.backgroundDim = style.dim
        updated.backgroundRevision = style.revision
        updated.saved = Date().timeIntervalSince1970
        WidgetSnapshot.saveLocalCache(updated)
        let resolvedBg = directBgData ?? WidgetSnapshot.loadBackgroundData(for: kind)
        let resolvedFrame = directFrame ?? WidgetSnapshot.photoFrame(for: kind)
        return (updated, resolvedBg, resolvedFrame)
    }
}

// MARK: - Curated Palette & Atmospheric Backdrop (with Zoom & Pan Framing)

private struct WidgetTheme {
    let start: Color
    let mid: Color
    let end: Color
    let accent: Color
    let orbA: Color
    let orbB: Color
    let icon: String

    static func forKind(_ kind: Int) -> WidgetTheme {
        switch kind {
        case 0: // Words to keep
            return WidgetTheme(
                start: Color(red: 230/255, green: 218/255, blue: 252/255),
                mid: Color(red: 218/255, green: 214/255, blue: 250/255),
                end: Color(red: 242/255, green: 216/255, blue: 244/255),
                accent: Color(red: 102/255, green: 74/255, blue: 186/255),
                orbA: Color(red: 156/255, green: 120/255, blue: 245/255),
                orbB: Color(red: 238/255, green: 156/255, blue: 214/255),
                icon: "quote.opening"
            )
        case 1: // Your little hearts
            return WidgetTheme(
                start: Color(red: 250/255, green: 222/255, blue: 242/255),
                mid: Color(red: 232/255, green: 218/255, blue: 252/255),
                end: Color(red: 218/255, green: 228/255, blue: 254/255),
                accent: Color(red: 158/255, green: 62/255, blue: 138/255),
                orbA: Color(red: 242/255, green: 136/255, blue: 198/255),
                orbB: Color(red: 152/255, green: 134/255, blue: 242/255),
                icon: "heart.fill"
            )
        case 2: // Hearts from us both
            return WidgetTheme(
                start: Color(red: 226/255, green: 218/255, blue: 252/255),
                mid: Color(red: 216/255, green: 230/255, blue: 254/255),
                end: Color(red: 244/255, green: 218/255, blue: 246/255),
                accent: Color(red: 98/255, green: 80/255, blue: 184/255),
                orbA: Color(red: 148/255, green: 124/255, blue: 244/255),
                orbB: Color(red: 128/255, green: 190/255, blue: 252/255),
                icon: "heart.circle.fill"
            )
        case 3: // A little love today
            return WidgetTheme(
                start: Color(red: 214/255, green: 234/255, blue: 255/255),
                mid: Color(red: 228/255, green: 222/255, blue: 254/255),
                end: Color(red: 252/255, green: 224/255, blue: 240/255),
                accent: Color(red: 76/255, green: 92/255, blue: 196/255),
                orbA: Color(red: 118/255, green: 180/255, blue: 252/255),
                orbB: Color(red: 246/255, green: 164/255, blue: 208/255),
                icon: "sun.max.fill"
            )
        case 4: // Our time together (All Time + Partner Mood)
            return WidgetTheme(
                start: Color(red: 222/255, green: 214/255, blue: 252/255),
                mid: Color(red: 214/255, green: 232/255, blue: 254/255),
                end: Color(red: 246/255, green: 220/255, blue: 248/255),
                accent: Color(red: 88/255, green: 70/255, blue: 186/255),
                orbA: Color(red: 134/255, green: 118/255, blue: 248/255),
                orbB: Color(red: 242/255, green: 150/255, blue: 214/255),
                icon: "infinity"
            )
        case 5: // Our shared streak
            return WidgetTheme(
                start: Color(red: 236/255, green: 220/255, blue: 252/255),
                mid: Color(red: 252/255, green: 230/255, blue: 218/255),
                end: Color(red: 224/255, green: 220/255, blue: 252/255),
                accent: Color(red: 118/255, green: 72/255, blue: 182/255),
                orbA: Color(red: 246/255, green: 176/255, blue: 118/255),
                orbB: Color(red: 158/255, green: 124/255, blue: 244/255),
                icon: "sparkles"
            )
        case 6: // How they're feeling (Partner Mood Spotlight)
            return WidgetTheme(
                start: Color(red: 252/255, green: 220/255, blue: 236/255),
                mid: Color(red: 238/255, green: 218/255, blue: 252/255),
                end: Color(red: 252/255, green: 230/255, blue: 218/255),
                accent: Color(red: 184/255, green: 54/255, blue: 118/255),
                orbA: Color(red: 248/255, green: 138/255, blue: 192/255),
                orbB: Color(red: 186/255, green: 140/255, blue: 250/255),
                icon: "heart.text.square.fill"
            )
        case 7: // Pinned Love Jar
            return WidgetTheme(
                start: Color(red: 252/255, green: 234/255, blue: 214/255),
                mid: Color(red: 244/255, green: 224/255, blue: 248/255),
                end: Color(red: 226/255, green: 220/255, blue: 252/255),
                accent: Color(red: 142/255, green: 76/255, blue: 158/255),
                orbA: Color(red: 250/255, green: 188/255, blue: 132/255),
                orbB: Color(red: 180/255, green: 140/255, blue: 246/255),
                icon: "envelope.open.fill"
            )
        case 8: // Song of the moment
            return WidgetTheme(
                start: Color(red: 216/255, green: 224/255, blue: 254/255),
                mid: Color(red: 234/255, green: 218/255, blue: 252/255),
                end: Color(red: 248/255, green: 220/255, blue: 238/255),
                accent: Color(red: 82/255, green: 74/255, blue: 192/255),
                orbA: Color(red: 122/255, green: 148/255, blue: 252/255),
                orbB: Color(red: 240/255, green: 146/255, blue: 206/255),
                icon: "music.note"
            )
        default: // 9: Our next milestone
            return WidgetTheme(
                start: Color(red: 226/255, green: 220/255, blue: 254/255),
                mid: Color(red: 218/255, green: 238/255, blue: 252/255),
                end: Color(red: 252/255, green: 232/255, blue: 218/255),
                accent: Color(red: 94/255, green: 74/255, blue: 186/255),
                orbA: Color(red: 138/255, green: 194/255, blue: 252/255),
                orbB: Color(red: 246/255, green: 178/255, blue: 142/255),
                icon: "calendar.badge.clock"
            )
        }
    }
}

private func widgetTargetSize(for family: WidgetFamily) -> CGSize {
    switch family {
    case .systemSmall: return CGSize(width: 440, height: 440)
    case .systemLarge: return CGSize(width: 820, height: 840)
    default: return CGSize(width: 840, height: 400)
    }
}

/// Pre-crops, zooms, pans, and composites a subtle readability vignette in standard sRGB so
/// WidgetKit renders crisp, vivid, full-color backdrops without gamma wash-out.
private func bakeWidgetBackdrop(image: UIImage, targetSize: CGSize, frame: WidgetPhotoFrame, dim: Double) -> UIImage {
    let clamped = frame.clamped
    let boxW = max(1, targetSize.width)
    let boxH = max(1, targetSize.height)
    let imgW = max(1, image.size.width)
    let imgH = max(1, image.size.height)
    let baseScale = max(boxW / imgW, boxH / imgH)
    let drawW = imgW * baseScale * CGFloat(clamped.scale)
    let drawH = imgH * baseScale * CGFloat(clamped.scale)
    let maxPanX = max(0, (drawW - boxW) / 2.0)
    let maxPanY = max(0, (drawH - boxH) / 2.0)
    let drawX = (boxW - drawW) / 2.0 + CGFloat(clamped.offsetX) * maxPanX
    let drawY = (boxH - drawH) / 2.0 + CGFloat(clamped.offsetY) * maxPanY

    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    format.preferredRange = .standard
    return UIGraphicsImageRenderer(size: CGSize(width: boxW, height: boxH), format: format).image { ctx in
        ctx.cgContext.interpolationQuality = .high
        UIColor.black.setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: boxW, height: boxH))
        image.draw(in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
        let topAlpha = CGFloat(min(0.42, max(0.04, dim * 0.22)))
        let midAlpha = CGFloat(min(0.52, max(0.08, dim * 0.36)))
        let botAlpha = CGFloat(min(0.72, max(0.18, dim * 0.72)))
        let colors = [
            UIColor(red: 0, green: 0, blue: 0, alpha: topAlpha).cgColor,
            UIColor(red: 0, green: 0, blue: 0, alpha: midAlpha).cgColor,
            UIColor(red: 0, green: 0, blue: 0, alpha: botAlpha).cgColor
        ] as CFArray
        let locations: [CGFloat] = [0.0, 0.55, 1.0]
        if let space = CGColorSpace(name: CGColorSpace.sRGB),
           let gradient = CGGradient(colorsSpace: space, colors: colors, locations: locations) {
            ctx.cgContext.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: boxH),
                options: []
            )
        }
    }
}

struct UniverseWidgetBackdrop: View {
    let kind: Int
    let backgroundImage: UIImage?
    let dim: Double
    var frame: WidgetPhotoFrame = WidgetPhotoFrame()
    var prebakedSize: CGSize? = nil

    var body: some View {
        let theme = WidgetTheme.forKind(kind)
        let clamped = frame.clamped
        ZStack {
            if let image = backgroundImage {
                if let prebakedSize {
                    let baked = bakeWidgetBackdrop(image: image, targetSize: prebakedSize, frame: clamped, dim: dim)
                    Color.clear
                        .overlay {
                            if #available(iOS 18.0, *) {
                                Image(uiImage: baked)
                                    .resizable()
                                    .widgetAccentedRenderingMode(.fullColor)
                                    .scaledToFill()
                            } else {
                                Image(uiImage: baked)
                                    .resizable()
                                    .scaledToFill()
                            }
                        }
                        .clipped()
                } else {
                    GeometryReader { geo in
                        let boxW = max(1, geo.size.width)
                        let boxH = max(1, geo.size.height)
                        let imgW = max(1, image.size.width)
                        let imgH = max(1, image.size.height)
                        let baseScale = max(boxW / imgW, boxH / imgH)
                        let drawW = imgW * baseScale * CGFloat(clamped.scale)
                        let drawH = imgH * baseScale * CGFloat(clamped.scale)
                        let maxPanX = max(0, (drawW - boxW) / 2.0)
                        let maxPanY = max(0, (drawH - boxH) / 2.0)
                        Image(uiImage: image)
                            .resizable()
                            .frame(width: drawW, height: drawH)
                            .position(
                                x: boxW / 2.0 + CGFloat(clamped.offsetX) * maxPanX,
                                y: boxH / 2.0 + CGFloat(clamped.offsetY) * maxPanY
                            )
                    }
                    .clipped()
                    LinearGradient(
                        colors: [
                            Color.black.opacity(min(0.42, max(0.04, dim * 0.22))),
                            Color.black.opacity(min(0.52, max(0.08, dim * 0.36))),
                            Color.black.opacity(min(0.72, max(0.18, dim * 0.72)))
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            } else {
                LinearGradient(
                    colors: [theme.start, theme.mid, theme.end],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [theme.orbA.opacity(0.44), theme.orbA.opacity(0.0)],
                    center: .topTrailing,
                    startRadius: 4,
                    endRadius: 155
                )
                RadialGradient(
                    colors: [theme.orbB.opacity(0.40), theme.orbB.opacity(0.0)],
                    center: .bottomLeading,
                    startRadius: 4,
                    endRadius: 150
                )
            }
        }
        .allowsHitTesting(false)
    }
}

/// Full widget card (backdrop + content) used by in-app previews, Home pinned widgets, and the photo editor.
struct UniverseWidgetCard: View {
    let entry: UniverseEntry
    let kind: Int
    var previewFamily: WidgetFamily = .systemMedium
    var photoOverride: UIImage? = nil
    var frameOverride: WidgetPhotoFrame? = nil
    var dimOverride: Double? = nil

    var body: some View {
        let photo = photoOverride ?? WidgetSnapshot.loadBackgroundData(for: kind).flatMap { UIImage(data: $0) }
        let activeFrame = frameOverride ?? WidgetSnapshot.photoFrame(for: kind)
        let activeDim = dimOverride ?? entry.value.backgroundDim
        let bakedSize: CGSize? = frameOverride == nil ? widgetTargetSize(for: previewFamily) : nil
        UniverseWidgetView(entry: entry, kind: kind, forcedFamily: previewFamily, hasPhotoOverride: photo != nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                UniverseWidgetBackdrop(kind: kind, backgroundImage: photo, dim: activeDim, frame: activeFrame, prebakedSize: bakedSize)
            }
            .clipped()
    }
}

struct UniverseWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let entry: UniverseEntry
    let kind: Int
    var forcedFamily: WidgetFamily? = nil
    var hasPhotoOverride: Bool? = nil

    private var family: WidgetFamily { forcedFamily ?? envFamily }
    private var isSmall: Bool { family == .systemSmall }
    private var isLarge: Bool { family == .systemLarge }
    private var content: WidgetPresentation { WidgetPresentation(kind: kind, date: entry.date, snapshot: entry.value) }
    private var theme: WidgetTheme { WidgetTheme.forKind(kind) }

    private var hasPhoto: Bool {
        if let hasPhotoOverride { return hasPhotoOverride }
        return WidgetSnapshot.loadBackgroundData(for: kind) != nil
    }

    private var primaryInk: Color { hasPhoto ? .white : Color(red: 26/255, green: 34/255, blue: 66/255) }
    private var secondaryInk: Color { hasPhoto ? Color.white.opacity(0.92) : Color(red: 74/255, green: 84/255, blue: 118/255) }
    private var accentInk: Color { hasPhoto ? Color(red: 242/255, green: 232/255, blue: 1.0) : theme.accent }
    private var tileFill: Color { hasPhoto ? Color.black.opacity(0.20) : Color.white.opacity(0.68) }
    private var tileStroke: Color { hasPhoto ? Color.white.opacity(0.28) : Color.white.opacity(0.88) }
    private var pillFill: Color { hasPhoto ? Color.black.opacity(0.28) : Color.white.opacity(0.82) }
    private var pillStroke: Color { hasPhoto ? Color.white.opacity(0.30) : theme.accent.opacity(0.22) }

    var body: some View {
        Group {
            if content.connected {
                switch kind {
                case 4: timeAndMoodBody
                case 6: partnerMoodBody
                case 7: loveJarBody
                case 8: momentSongBody
                case 9: milestoneBody
                default: standardBody
                }
            } else {
                standardBody
            }
        }
        .foregroundColor(primaryInk)
        .shadow(color: hasPhoto ? Color.black.opacity(0.55) : Color.clear, radius: 3, x: 0, y: 1)
        .padding(isSmall ? 11 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(URL(string: "asechka://home"))
    }

    // MARK: - Header Bar

    private func headerBar(trailingPill: String? = nil) -> some View {
        HStack(spacing: 6) {
            Image(systemName: theme.icon)
                .font(.system(size: isSmall ? 10 : 11, weight: .bold))
                .foregroundColor(accentInk)
                .frame(width: isSmall ? 20 : 22, height: isSmall ? 20 : 22)
                .background(pillFill, in: Circle())
                .overlay(Circle().stroke(pillStroke, lineWidth: 0.8))
            Text(content.title)
                .font(.system(size: isSmall ? 10 : 11.5, weight: .bold, design: .rounded))
                .foregroundColor(hasPhoto ? .white : theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if let trailingPill, !trailingPill.isEmpty, !isSmall {
                Text(trailingPill)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(hasPhoto ? .white : theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(pillFill, in: Capsule())
                    .overlay(Capsule().stroke(pillStroke, lineWidth: 0.8))
            }
        }
    }

    // MARK: - Kind 4: All Time Info + Partner's Selected Mood

    @ViewBuilder
    private var timeAndMoodBody: some View {
        let nextMo = content.nextMonthInfo
        let nextYr = content.nextYearInfo
        let milestone = content.nextMilestoneInfo
        let partnerMood = content.partnerMoodChip
        let partnerStatus = content.partnerStatusLine

        if isSmall {
            VStack(alignment: .leading, spacing: 5) {
                headerBar()
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(WidgetSnapshot.number(content.elapsedDays))
                            .font(.system(size: 25, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("days")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(secondaryInk)
                    }
                    if content.value.since > 0 {
                        Text(content.clockStart, style: .timer)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(accentInk)
                            .lineLimit(1)
                    }
                    Text("\(content.breakdownText) · Next mo \(nextMo.daysRemaining)d")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(tileFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(tileStroke, lineWidth: 0.8))

                Spacer(minLength: 0)

                if !partnerMood.isEmpty {
                    moodPill(partnerMood, compact: true)
                } else {
                    Text("Waiting for \(content.resolvedPartnerName) ♡")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(secondaryInk)
                        .lineLimit(1)
                }
            }
        } else if isLarge {
            VStack(alignment: .leading, spacing: 10) {
                headerBar(trailingPill: "Live · ET")

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(WidgetSnapshot.number(content.elapsedDays))
                                .font(.system(size: 36, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                            Text("days together")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(secondaryInk)
                        }
                        Spacer(minLength: 4)
                        Text(content.breakdownText)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(accentInk)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(pillFill, in: Capsule())
                            .overlay(Capsule().stroke(pillStroke, lineWidth: 0.8))
                    }
                    HStack(spacing: 8) {
                        if content.value.since > 0 {
                            Text(content.clockStart, style: .timer)
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(accentInk)
                        }
                        Spacer(minLength: 4)
                        Text("Since \(content.sinceFormatted)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(tileStroke, lineWidth: 0.9))

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        timeMiniCard(
                            label: "Started talking",
                            value: content.talkingDateShort.isEmpty ? "—" : content.talkingDateShort,
                            detail: content.talkingDays > 0 ? "\(WidgetSnapshot.number(content.talkingDays)) days ago" : "First chapter"
                        )
                        timeMiniCard(
                            label: "Next month",
                            value: nextMo.dateText,
                            detail: nextMo.daysRemaining == 0 ? "Today ♡" : "in \(nextMo.daysRemaining) \(nextMo.daysRemaining == 1 ? "day" : "days")"
                        )
                    }
                    HStack(spacing: 8) {
                        timeMiniCard(
                            label: "Anniversary",
                            value: nextYr.dateText,
                            detail: nextYr.daysRemaining == 0 ? "Today ♡" : "in \(nextYr.daysRemaining) \(nextYr.daysRemaining == 1 ? "day" : "days")"
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Milestone · \(milestone.label)")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(accentInk)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text("in \(milestone.remaining)d")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundColor(primaryInk)
                            }
                            progressBar(milestone.progress)
                            Text("\(Int(milestone.progress * 100))% there ♡")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundColor(secondaryInk)
                                .lineLimit(1)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(tileFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(tileStroke, lineWidth: 0.8))
                    }
                }

                // Partner's Mood & Status Card (strictly other person)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(content.resolvedPartnerName.uppercased())’S MOOD")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.3)
                            .foregroundColor(accentInk)
                        Spacer()
                        if !content.partnerMoodTimeText.isEmpty {
                            Text(content.partnerMoodTimeText)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(secondaryInk)
                        }
                    }
                    if !partnerMood.isEmpty {
                        moodPill(partnerMood, compact: false)
                    } else {
                        Text("♡ Waiting for \(content.resolvedPartnerName)’s mood")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(secondaryInk)
                    }
                    if !partnerStatus.isEmpty {
                        Text(partnerStatus)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tileFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(tileStroke, lineWidth: 0.8))
            }
        } else {
            VStack(alignment: .leading, spacing: 7) {
                headerBar(trailingPill: !partnerMood.isEmpty ? partnerMood : content.breakdownText)

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(WidgetSnapshot.number(content.elapsedDays))
                                .font(.system(size: 27, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Text("days")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundColor(secondaryInk)
                        }
                        Text(content.breakdownText)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundColor(accentInk)
                            .lineLimit(1)
                        if content.value.since > 0 {
                            Text(content.clockStart, style: .timer)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        Spacer(minLength: 0)
                        Text("Since \(content.sinceShortDate)")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(tileFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(tileStroke, lineWidth: 0.8))

                    VStack(alignment: .leading, spacing: 4) {
                        timeStatRow("Next mo", "\(nextMo.dateText) · \(nextMo.daysRemaining)d")
                        timeStatRow("Anniv", "\(nextYr.dateText) · \(nextYr.daysRemaining)d")
                        if !content.talkingDateShort.isEmpty {
                            timeStatRow("Talked", "\(content.talkingDateShort) · \(content.talkingDays)d")
                        }
                        Spacer(minLength: 0)
                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack {
                                Text("Next \(milestone.label)")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(accentInk)
                                Spacer(minLength: 2)
                                Text("in \(milestone.remaining)d")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundColor(primaryInk)
                            }
                            progressBar(milestone.progress)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(tileFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(tileStroke, lineWidth: 0.8))
                }
                .frame(maxHeight: .infinity)

                HStack(spacing: 6) {
                    if !partnerStatus.isEmpty {
                        Text(partnerStatus)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundColor(hasPhoto ? .white : theme.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(pillFill, in: Capsule())
                            .overlay(Capsule().stroke(pillStroke, lineWidth: 0.6))
                    } else if partnerMood.isEmpty {
                        Text("♡ Waiting for \(content.resolvedPartnerName)’s mood")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text("Saved · " + WidgetSnapshot.stamp(Date(timeIntervalSince1970: entry.value.saved)))
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundColor(secondaryInk.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        }
    }

    // MARK: - Kind 6: Partner's Mood Spotlight (Missing You / Sending a Kiss / Status)

    private var partnerMoodBody: some View {
        let hasMood = content.hasPartnerMood
        let sym = hasMood ? content.resolvedPartnerMoodSymbol : "♡"
        let label = hasMood ? content.resolvedPartnerMoodLabel : "Waiting for a mood"
        let partner = content.resolvedPartnerName
        let status = content.partnerStatusLine
        return VStack(alignment: .leading, spacing: isSmall ? 6 : 8) {
            headerBar(trailingPill: partner)
            VStack(alignment: .leading, spacing: isSmall ? 5 : 8) {
                HStack(spacing: isSmall ? 8 : 12) {
                    Text(sym)
                        .font(.system(size: isSmall ? 26 : (isLarge ? 42 : 34)))
                        .frame(width: isSmall ? 40 : (isLarge ? 62 : 52), height: isSmall ? 40 : (isLarge ? 62 : 52))
                        .background(pillFill, in: Circle())
                        .overlay(Circle().stroke(pillStroke, lineWidth: 1))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(partner.uppercased())
                            .font(.system(size: isSmall ? 8.5 : 9.5, weight: .bold))
                            .tracking(1.1)
                            .foregroundColor(accentInk)
                            .lineLimit(1)
                        Text(label)
                            .font(.system(size: isSmall ? 15 : (isLarge ? 25 : 21), weight: .heavy, design: .rounded))
                            .lineLimit(2)
                            .minimumScaleFactor(0.72)
                        if !content.partnerMoodTimeText.isEmpty && !isSmall {
                            Text("Sent · \(content.partnerMoodTimeText)")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundColor(secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                if !status.isEmpty {
                    Text(status)
                        .font(.system(size: isSmall ? 10 : (isLarge ? 14 : 11.5), weight: .semibold, design: .rounded))
                        .foregroundColor(primaryInk)
                        .lineLimit(isLarge ? 3 : 2)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(pillFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                } else if isLarge {
                    Text("Whenever \(partner) taps Missing you, Sending a kiss, or sets a note, it appears right here.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(secondaryInk)
                }
            }
            .padding(isSmall ? 9 : 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(tileStroke, lineWidth: 0.8))

            HStack {
                Text("\(partner)’s live mood")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundColor(accentInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !isSmall {
                    Text("Saved · " + WidgetSnapshot.stamp(Date(timeIntervalSince1970: entry.value.saved)))
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundColor(secondaryInk.opacity(0.85))
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - Kind 7: Pinned Love Jar Note

    private var loveJarBody: some View {
        VStack(alignment: .leading, spacing: isSmall ? 6 : 8) {
            headerBar(trailingPill: content.hasPinnedNote ? "From \(content.pinnedAuthorDisplay) ♡" : "Love Jar")
            VStack(alignment: .leading, spacing: isSmall ? 4 : 6) {
                if content.hasPinnedNote {
                    Text("FROM \(content.pinnedAuthorDisplay.uppercased())")
                        .font(.system(size: 8.5, weight: .bold))
                        .tracking(1.1)
                        .foregroundColor(accentInk)
                    Text("“\(content.value.pinnedNoteText)”")
                        .font(.system(size: isSmall ? 12.5 : (isLarge ? 21 : 15.5), weight: .semibold, design: .rounded))
                        .lineSpacing(2)
                        .lineLimit(isSmall ? 4 : (isLarge ? 7 : 3))
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("No pinned note yet")
                        .font(.system(size: isSmall ? 13 : 16, weight: .bold, design: .rounded))
                    Text("Pin a warm Love Jar note in Asechka to keep it on your Home Screen ♡")
                        .font(.system(size: isSmall ? 9.5 : 11, weight: .medium))
                        .foregroundColor(secondaryInk)
                        .lineLimit(3)
                }
            }
            .padding(isSmall ? 9 : 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(tileStroke, lineWidth: 0.8))

            HStack(spacing: 6) {
                if !content.partnerMoodChip.isEmpty && !isSmall {
                    moodPill(content.partnerMoodChip, compact: true)
                }
                Spacer(minLength: 4)
                Text(content.hasPinnedNote && !content.value.pinnedNoteAt.isEmpty ? WidgetSnapshot.time(content.value.pinnedNoteAt) : "Saved · " + WidgetSnapshot.stamp(Date(timeIntervalSince1970: entry.value.saved)))
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundColor(secondaryInk.opacity(0.85))
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Kind 8: Song of the Moment

    private var momentSongBody: some View {
        VStack(alignment: .leading, spacing: isSmall ? 6 : 8) {
            headerBar(trailingPill: content.songPickerDisplay)
            VStack(alignment: .leading, spacing: isSmall ? 4 : 7) {
                HStack(spacing: isSmall ? 8 : 12) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: isSmall ? 18 : (isLarge ? 28 : 22), weight: .bold))
                        .foregroundColor(accentInk)
                        .frame(width: isSmall ? 36 : (isLarge ? 56 : 46), height: isSmall ? 36 : (isLarge ? 56 : 46))
                        .background(pillFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(pillStroke, lineWidth: 0.9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(content.hasSong ? content.value.songTitle : "No song picked")
                            .font(.system(size: isSmall ? 13.5 : (isLarge ? 21 : 17), weight: .heavy, design: .rounded))
                            .lineLimit(isSmall ? 2 : 1)
                            .minimumScaleFactor(0.75)
                        Text(content.hasSong ? content.value.songArtist : "Pick one on repeat in Asechka")
                            .font(.system(size: isSmall ? 10 : (isLarge ? 14 : 12), weight: .semibold))
                            .foregroundColor(secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                if !content.value.songNote.isEmpty && !isSmall {
                    Text("“\(content.value.songNote)”")
                        .font(.system(size: isLarge ? 13 : 10.5, weight: .medium, design: .rounded))
                        .foregroundColor(primaryInk.opacity(0.92))
                        .lineLimit(isLarge ? 3 : 2)
                }
            }
            .padding(isSmall ? 9 : 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(tileStroke, lineWidth: 0.8))

            HStack(spacing: 6) {
                if !content.partnerMoodChip.isEmpty && !isSmall {
                    moodPill(content.partnerMoodChip, compact: true)
                }
                Spacer(minLength: 4)
                Text("Saved · " + WidgetSnapshot.stamp(Date(timeIntervalSince1970: entry.value.saved)))
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundColor(secondaryInk.opacity(0.85))
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Kind 9: Our Next Milestone Countdown

    private var milestoneBody: some View {
        let nextMo = content.nextMonthInfo
        let nextYr = content.nextYearInfo
        let ms = content.nextMilestoneInfo
        return VStack(alignment: .leading, spacing: isSmall ? 6 : 8) {
            headerBar(trailingPill: "Next \(ms.label) · in \(ms.remaining)d")
            if isSmall {
                VStack(alignment: .leading, spacing: 5) {
                    Text("NEXT \(ms.label.uppercased())")
                        .font(.system(size: 8.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundColor(accentInk)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(ms.remaining)")
                            .font(.system(size: 27, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                        Text(ms.remaining == 1 ? "day left" : "days left")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(secondaryInk)
                    }
                    progressBar(ms.progress)
                    Text("Next mo \(nextMo.dateText) · \(nextMo.daysRemaining)d")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(secondaryInk)
                        .lineLimit(1)
                }
                .padding(9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(tileFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(tileStroke, lineWidth: 0.8))
            } else {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        timeMiniCard(
                            label: "Next month",
                            value: nextMo.dateText,
                            detail: nextMo.daysRemaining == 0 ? "Today ♡" : "in \(nextMo.daysRemaining) \(nextMo.daysRemaining == 1 ? "day" : "days")"
                        )
                        timeMiniCard(
                            label: "Anniversary",
                            value: nextYr.dateText,
                            detail: nextYr.daysRemaining == 0 ? "Today ♡" : "in \(nextYr.daysRemaining) \(nextYr.daysRemaining == 1 ? "day" : "days")"
                        )
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("MILESTONE · \(ms.label.uppercased())")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.8)
                                .foregroundColor(accentInk)
                            Spacer()
                            Text("\(ms.remaining)d left · \(Int(ms.progress * 100))%")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundColor(primaryInk)
                        }
                        progressBar(ms.progress)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(tileFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(tileStroke, lineWidth: 0.8))
                }
                .frame(maxHeight: .infinity)
            }
            HStack(spacing: 6) {
                if !content.partnerMoodChip.isEmpty && !isSmall {
                    moodPill(content.partnerMoodChip, compact: true)
                } else if !content.talkingDateShort.isEmpty {
                    Text("Talked since \(content.talkingDateShort) · \(content.talkingDays)d")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundColor(secondaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if !isSmall {
                    Text("Saved · " + WidgetSnapshot.stamp(Date(timeIntervalSince1970: entry.value.saved)))
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundColor(secondaryInk.opacity(0.85))
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - Standard Upgraded Widgets (Kinds 0, 1, 2, 3, 5 + Disconnected State)

    private var standardBody: some View {
        VStack(alignment: .leading, spacing: isSmall ? 6 : 8) {
            headerBar(trailingPill: content.subtitle)
            Group {
                if kind == 0 {
                    VStack(alignment: .leading, spacing: isSmall ? 4 : 6) {
                        HStack(alignment: .top, spacing: isSmall ? 4 : 10) {
                            if !isSmall {
                                Text("“")
                                    .font(.system(size: isLarge ? 56 : 44, weight: .bold, design: .serif))
                                    .foregroundColor(accentInk.opacity(0.55))
                                    .offset(y: -6)
                                    .accessibilityHidden(true)
                            }
                            Text(isSmall ? "“\(content.quote)”" : content.quote)
                                .font(.system(size: isSmall ? 13.5 : (isLarge ? 23 : 17.5), weight: .semibold, design: .rounded))
                                .lineSpacing(2)
                                .lineLimit(isSmall ? 4 : (isLarge ? 6 : 3))
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(isSmall ? 9 : 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(tileStroke, lineWidth: 0.8))
                } else if content.connected {
                    if isSmall {
                        VStack(alignment: .leading, spacing: 5) {
                            metricTile(label: content.leftLabel, value: content.leftValue, note: content.leftNote, timer: false, compact: true)
                            if kind == 2 || kind == 3 || kind == 5 {
                                Text("\(content.rightLabel): \(content.rightValue)")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundColor(accentInk)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(pillFill, in: Capsule())
                                    .overlay(Capsule().stroke(pillStroke, lineWidth: 0.7))
                            }
                        }
                    } else if isLarge {
                        VStack(spacing: 10) {
                            HStack(spacing: 10) {
                                metricTile(label: content.leftLabel, value: content.leftValue, note: content.leftNote, timer: false, compact: false)
                                metricTile(label: content.rightLabel, value: content.rightValue, note: content.rightNote, timer: false, compact: false)
                            }
                            if !content.partnerMoodChip.isEmpty {
                                HStack(spacing: 6) {
                                    moodPill(content.partnerMoodChip, compact: false)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    } else {
                        HStack(spacing: 9) {
                            metricTile(label: content.leftLabel, value: content.leftValue, note: content.leftNote, timer: false, compact: false)
                            metricTile(label: content.rightLabel, value: content.rightValue, note: content.rightNote, timer: false, compact: false)
                        }
                    }
                } else {
                    HStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: isSmall ? 20 : 26))
                            .foregroundColor(accentInk)
                            .frame(width: isSmall ? 36 : 44, height: isSmall ? 36 : 44)
                            .background(pillFill, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Open Asechka ♡")
                                .font(.system(size: isSmall ? 14 : 19, weight: .bold, design: .rounded))
                            Text("Connect our saved moments in the app.")
                                .font(.system(size: 10))
                                .foregroundColor(secondaryInk)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(tileStroke, lineWidth: 0.8))
                }
            }
            .frame(maxHeight: .infinity)

            HStack(spacing: 6) {
                if !content.statusLine.isEmpty {
                    Text(content.statusLine)
                        .font(.system(size: isSmall ? 9 : 10, weight: .semibold, design: .rounded))
                        .foregroundColor(hasPhoto ? .white : theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(pillFill, in: Capsule())
                        .overlay(Capsule().stroke(pillStroke, lineWidth: 0.6))
                }
                Spacer(minLength: 2)
                if content.connected && (kind == 1 || kind == 2 || kind == 3) {
                    Button(intent: SendQuickHeartIntent()) {
                        HStack(spacing: 3) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("+1")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(hasPhoto ? .white : theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(pillFill, in: Capsule())
                        .overlay(Capsule().stroke(pillStroke, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                } else if !isSmall || content.statusLine.isEmpty {
                    Text(content.connected ? "Saved · " + WidgetSnapshot.stamp(Date(timeIntervalSince1970: entry.value.saved)) : "asechka. · tap to connect")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundColor(secondaryInk.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        }
    }

    // MARK: - Reusable Glass Subviews

    private func metricTile(label: String, value: String, note: String, timer: Bool, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 3) {
            Text(label.uppercased())
                .font(.system(size: compact ? 8.5 : 9.5, weight: .bold))
                .tracking(0.8)
                .foregroundColor(accentInk)
                .lineLimit(1)
            Group {
                if timer { Text(content.clockStart, style: .timer).monospacedDigit() }
                else { Text(value) }
            }
            .font(.system(size: compact ? 21 : (kind == 1 && label == content.rightLabel ? 16 : 24), weight: .heavy, design: .rounded))
            .monospacedDigit()
            .lineLimit(kind == 1 && label == content.rightLabel ? 2 : 1)
            .minimumScaleFactor(0.62)
            Text(note)
                .font(.system(size: compact ? 9 : 10, weight: .medium))
                .foregroundColor(secondaryInk)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
        }
        .padding(.horizontal, compact ? 9 : 11)
        .padding(.vertical, compact ? 7 : 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(tileStroke, lineWidth: 0.8))
    }

    private func timeMiniCard(label: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label.uppercased())
                .font(.system(size: 8.5, weight: .bold))
                .tracking(0.7)
                .foregroundColor(accentInk)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(detail)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(secondaryInk)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(tileStroke, lineWidth: 0.8))
    }

    private func timeStatRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(secondaryInk)
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(value)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundColor(primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
    }

    private func moodPill(_ text: String, compact: Bool) -> some View {
        Text(text)
            .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold, design: .rounded))
            .foregroundColor(hasPhoto ? .white : theme.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, compact ? 7 : 9)
            .padding(.vertical, compact ? 3 : 4)
            .background(pillFill, in: Capsule())
            .overlay(Capsule().stroke(pillStroke, lineWidth: 0.8))
    }

    private func progressBar(_ progress: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(hasPhoto ? Color.white.opacity(0.24) : theme.accent.opacity(0.16))
                Capsule()
                    .fill(hasPhoto ? Color.white : theme.accent)
                    .frame(width: max(6, geo.size.width * CGFloat(min(1.0, max(0.08, progress)))))
            }
        }
        .frame(height: 5)
    }
}

private func widgetDescription(for kind: Int) -> String {
    switch kind {
    case 4: return "All our time milestones, live clock, and your partner’s selected mood."
    case 6: return "See your partner’s live mood (Missing you, Sending a kiss) and status note."
    case 7: return "Keep your pinned Love Jar note right on your Home Screen."
    case 8: return "Show your shared Song of the Moment on repeat."
    case 9: return "Count down to your next monthiversary, anniversary, and day milestone."
    default: return "Our saved moments, side by side. Tap to open Asechka."
    }
}

private struct UniverseWidgetRoot: View {
    @Environment(\.widgetFamily) private var family
    let entry: UniverseEntry
    let kind: Int

    var body: some View {
        let photoData = entry.backgroundData ?? WidgetSnapshot.loadBackgroundData(for: kind)
        let photo = photoData.flatMap { UIImage(data: $0) }
        let frame = entry.backgroundData != nil ? entry.photoFrame : WidgetSnapshot.photoFrame(for: kind)
        let targetSize = widgetTargetSize(for: family)
        UniverseWidgetView(entry: entry, kind: kind, hasPhotoOverride: photo != nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                UniverseWidgetBackdrop(kind: kind, backgroundImage: photo, dim: entry.value.backgroundDim, frame: frame, prebakedSize: targetSize)
                    .ignoresSafeArea()
            }
            .environment(\.colorScheme, photo != nil ? .dark : .light)
            .containerBackground(for: .widget) {
                if photo != nil {
                    Color.black
                } else {
                    WidgetTheme.forKind(kind).mid
                }
            }
    }
}

private func makeUniverseConfiguration(kind: Int) -> some WidgetConfiguration {
    AppIntentConfiguration(kind: "asechka.widget.\(kind)", intent: AsechkaWidgetIntent.self, provider: UniverseProvider(kind: kind)) { entry in
        UniverseWidgetRoot(entry: entry, kind: kind)
    }
    .configurationDisplayName(WidgetPresentation.titles[kind])
    .description(widgetDescription(for: kind))
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    .contentMarginsDisabled()
}

struct UniverseWidget: Widget {
    let kind: Int
    init() { kind = 0 }
    init(kind: Int) { self.kind = kind }
    var body: some WidgetConfiguration { makeUniverseConfiguration(kind: kind) }
}

#if WIDGET_EXTENSION
struct WordsWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 0) } }
struct YourHeartsWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 1) } }
struct BothHeartsWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 2) } }
struct TodayWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 3) } }
struct TogetherWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 4) } }
struct StreakWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 5) } }
struct PartnerMoodWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 6) } }
struct LoveJarWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 7) } }
struct MomentSongWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 8) } }
struct MilestoneWidget: Widget { var body: some WidgetConfiguration { makeUniverseConfiguration(kind: 9) } }
@main struct AsechkaWidgetBundle: WidgetBundle {
    var body: some Widget {
        WordsWidget()
        YourHeartsWidget()
        BothHeartsWidget()
        TodayWidget()
        TogetherWidget()
        StreakWidget()
        PartnerMoodWidget()
        LoveJarWidget()
        MomentSongWidget()
        MilestoneWidget()
    }
}
#endif
