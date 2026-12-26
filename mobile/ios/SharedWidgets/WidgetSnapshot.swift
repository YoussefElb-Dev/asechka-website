import Foundation
import WidgetKit

struct WidgetPhotoFrame: Codable, Equatable {
    var scale: Double = 1.0
    var offsetX: Double = 0.0
    var offsetY: Double = 0.0

    var clamped: WidgetPhotoFrame {
        WidgetPhotoFrame(
            scale: min(3.0, max(1.0, scale)),
            offsetX: min(1.0, max(-1.0, offsetX)),
            offsetY: min(1.0, max(-1.0, offsetY))
        )
    }
}

struct WidgetStyleConfig: Codable, Equatable {
    var dim: Double = 0.42
    var revision: Int = 0
    var frames: [String: WidgetPhotoFrame] = [:]
    var remoteRevision: Int = 0
    var remoteActor: String = ""

    init(dim: Double = 0.42, revision: Int = 0, frames: [String: WidgetPhotoFrame] = [:], remoteRevision: Int = 0, remoteActor: String = "") {
        self.dim = dim
        self.revision = revision
        self.frames = frames
        self.remoteRevision = remoteRevision
        self.remoteActor = remoteActor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dim = try c.decodeIfPresent(Double.self, forKey: .dim) ?? 0.42
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        frames = try c.decodeIfPresent([String: WidgetPhotoFrame].self, forKey: .frames) ?? [:]
        remoteRevision = try c.decodeIfPresent(Int.self, forKey: .remoteRevision) ?? 0
        remoteActor = try c.decodeIfPresent(String.self, forKey: .remoteActor) ?? ""
    }
}

struct WidgetSnapshot: Codable {
    static let group = "group.app.asechka.shared"
    var actor = "asnat"
    var quotes: [String] = []
    var asnat = 0; var youssef = 0; var todayAsnat = 0; var todayYoussef = 0
    var lastAsnat = ""; var lastYoussef = ""
    var days = 0; var lives = 0; var todayComplete = false
    var ledger: [String: [String: Int]] = [:]
    var policyStarted = "2026-10-12"; var policySeed = "2026-10-25"; var seedDays = 13
    var since: Double = 0; var saved: Double = 0; var day = ""
    var startedTalkingAt = "2026-09-27"
    var partnerVibe = ""; var partnerStatus = ""
    var partnerMoodId = ""; var partnerMoodSymbol = ""; var partnerMoodLabel = ""; var partnerMoodSentAt = ""; var partnerName = ""
    var ownMoodSymbol = ""; var ownMoodLabel = ""; var ownName = ""
    var ownStatus = ""
    var pinnedNoteText = ""; var pinnedNoteAuthor = ""; var pinnedNoteAt = ""
    var songTitle = ""; var songArtist = ""; var songNote = ""; var songActor = ""
    var backgroundRevision = 0
    var backgroundDim: Double = 0.42

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        actor = try c.decodeIfPresent(String.self, forKey: .actor) ?? "asnat"
        quotes = try c.decodeIfPresent([String].self, forKey: .quotes) ?? []
        asnat = try c.decodeIfPresent(Int.self, forKey: .asnat) ?? 0
        youssef = try c.decodeIfPresent(Int.self, forKey: .youssef) ?? 0
        todayAsnat = try c.decodeIfPresent(Int.self, forKey: .todayAsnat) ?? 0
        todayYoussef = try c.decodeIfPresent(Int.self, forKey: .todayYoussef) ?? 0
        lastAsnat = try c.decodeIfPresent(String.self, forKey: .lastAsnat) ?? ""
        lastYoussef = try c.decodeIfPresent(String.self, forKey: .lastYoussef) ?? ""
        days = try c.decodeIfPresent(Int.self, forKey: .days) ?? 0
        lives = try c.decodeIfPresent(Int.self, forKey: .lives) ?? 0
        todayComplete = try c.decodeIfPresent(Bool.self, forKey: .todayComplete) ?? false
        ledger = try c.decodeIfPresent([String: [String: Int]].self, forKey: .ledger) ?? [:]
        policyStarted = try c.decodeIfPresent(String.self, forKey: .policyStarted) ?? "2026-10-12"
        policySeed = try c.decodeIfPresent(String.self, forKey: .policySeed) ?? "2026-10-25"
        seedDays = try c.decodeIfPresent(Int.self, forKey: .seedDays) ?? 13
        since = try c.decodeIfPresent(Double.self, forKey: .since) ?? 0
        saved = try c.decodeIfPresent(Double.self, forKey: .saved) ?? 0
        day = try c.decodeIfPresent(String.self, forKey: .day) ?? ""
        startedTalkingAt = try c.decodeIfPresent(String.self, forKey: .startedTalkingAt) ?? "2026-09-27"
        partnerVibe = try c.decodeIfPresent(String.self, forKey: .partnerVibe) ?? ""
        partnerStatus = try c.decodeIfPresent(String.self, forKey: .partnerStatus) ?? ""
        partnerMoodId = try c.decodeIfPresent(String.self, forKey: .partnerMoodId) ?? ""
        partnerMoodSymbol = try c.decodeIfPresent(String.self, forKey: .partnerMoodSymbol) ?? ""
        partnerMoodLabel = try c.decodeIfPresent(String.self, forKey: .partnerMoodLabel) ?? ""
        partnerMoodSentAt = try c.decodeIfPresent(String.self, forKey: .partnerMoodSentAt) ?? ""
        partnerName = try c.decodeIfPresent(String.self, forKey: .partnerName) ?? ""
        ownMoodSymbol = try c.decodeIfPresent(String.self, forKey: .ownMoodSymbol) ?? ""
        ownMoodLabel = try c.decodeIfPresent(String.self, forKey: .ownMoodLabel) ?? ""
        ownName = try c.decodeIfPresent(String.self, forKey: .ownName) ?? ""
        ownStatus = try c.decodeIfPresent(String.self, forKey: .ownStatus) ?? ""
        pinnedNoteText = try c.decodeIfPresent(String.self, forKey: .pinnedNoteText) ?? ""
        pinnedNoteAuthor = try c.decodeIfPresent(String.self, forKey: .pinnedNoteAuthor) ?? ""
        pinnedNoteAt = try c.decodeIfPresent(String.self, forKey: .pinnedNoteAt) ?? ""
        songTitle = try c.decodeIfPresent(String.self, forKey: .songTitle) ?? ""
        songArtist = try c.decodeIfPresent(String.self, forKey: .songArtist) ?? ""
        songNote = try c.decodeIfPresent(String.self, forKey: .songNote) ?? ""
        songActor = try c.decodeIfPresent(String.self, forKey: .songActor) ?? ""
        backgroundRevision = try c.decodeIfPresent(Int.self, forKey: .backgroundRevision) ?? 0
        backgroundDim = try c.decodeIfPresent(Double.self, forKey: .backgroundDim) ?? 0.42
    }

    static let sharedContainer: URL? = {
        var groups = [group]
        // Sideload signers may rename the requested group. Read only this bundle's profile;
        // iOS still decides which containers the signed app/extension may access.
        if let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: profile) {
            groups += provisionedGroups(in: data)
        }
        for name in groups {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name),
               FileManager.default.isWritableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }()

    private static var localFallbackDirectory: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent("AsechkaWidgets", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var cachesFallbackDirectory: URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent("AsechkaWidgets", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var assetDirectories: [URL] {
        var dirs: [URL] = []
        if let shared = sharedContainer { dirs.append(shared) }
        if let local = localFallbackDirectory, !dirs.contains(local) { dirs.append(local) }
        if let caches = cachesFallbackDirectory, !dirs.contains(caches) { dirs.append(caches) }
        return dirs
    }

    static var storageURL: URL? { sharedContainer?.appendingPathComponent("widgets.json") }

    static func frameKey(for kind: Int?) -> String {
        if let kind { return String(kind) }
        return "all"
    }

    static func backgroundFilename(for kind: Int?) -> String {
        if let kind { return "widget-bg-\(kind).jpg" }
        return "widget-bg-all.jpg"
    }

    private static func bgDefaultsKey(for targetKey: String) -> String {
        "asechka.widget.bg.\(targetKey)"
    }

    static func loadStyleConfig() -> WidgetStyleConfig {
        var best: WidgetStyleConfig? = nil
        for dir in assetDirectories {
            let url = dir.appendingPathComponent("widget-style.json")
            if let data = try? Data(contentsOf: url),
               let cfg = try? JSONDecoder().decode(WidgetStyleConfig.self, from: data) {
                if best == nil || cfg.revision > best!.revision { best = cfg }
            }
        }
        if let data = sharedDefaults.data(forKey: "asechka.widget.style") ?? UserDefaults.standard.data(forKey: "asechka.widget.style"),
           let cfg = try? JSONDecoder().decode(WidgetStyleConfig.self, from: data) {
            if best == nil || cfg.revision > best!.revision { best = cfg }
        }
        return best ?? WidgetStyleConfig()
    }

    @discardableResult
    static func applyRemoteStyle(
        actor: String,
        dim: Double,
        remoteRevision: Int,
        frames: [String: WidgetPhotoFrame],
        hasAll: Bool,
        kinds: [Int],
        downloadedImages: [String: Data]
    ) -> WidgetStyleConfig {
        let kindSet = Set(kinds)
        if !hasAll {
            UserDefaults.standard.removeObject(forKey: bgDefaultsKey(for: "all"))
            sharedDefaults.removeObject(forKey: bgDefaultsKey(for: "all"))
        }
        for k in 0..<10 where !kindSet.contains(k) {
            UserDefaults.standard.removeObject(forKey: bgDefaultsKey(for: String(k)))
            sharedDefaults.removeObject(forKey: bgDefaultsKey(for: String(k)))
        }
        for (targetKey, data) in downloadedImages where !data.isEmpty {
            UserDefaults.standard.set(data, forKey: bgDefaultsKey(for: targetKey))
            sharedDefaults.set(data, forKey: bgDefaultsKey(for: targetKey))
        }
        for dir in assetDirectories {
            if !hasAll {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(backgroundFilename(for: nil)))
            }
            for k in 0..<10 where !kindSet.contains(k) {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(backgroundFilename(for: k)))
            }
            for (targetKey, data) in downloadedImages where !data.isEmpty {
                let fileName = targetKey == "all" ? backgroundFilename(for: nil) : "widget-bg-\(targetKey).jpg"
                try? data.write(to: dir.appendingPathComponent(fileName), options: .atomic)
            }
        }
        let current = loadStyleConfig()
        let merged = WidgetStyleConfig(
            dim: dim,
            revision: max(current.revision + 1, remoteRevision),
            frames: frames,
            remoteRevision: remoteRevision,
            remoteActor: actor
        )
        return saveStyleConfig(merged)
    }

    @discardableResult
    static func saveStyleConfig(_ config: WidgetStyleConfig) -> WidgetStyleConfig {
        var next = config
        next.dim = min(0.75, max(0.12, next.dim))
        for (k, f) in next.frames { next.frames[k] = f.clamped }
        if let data = try? JSONEncoder().encode(next) {
            UserDefaults.standard.set(data, forKey: "asechka.widget.style")
            sharedDefaults.set(data, forKey: "asechka.widget.style")
            for dir in assetDirectories {
                let url = dir.appendingPathComponent("widget-style.json")
                try? data.write(to: url, options: .atomic)
            }
        }
        return next
    }

    @discardableResult
    static func saveBackgroundImage(_ data: Data?, for kind: Int?) -> Int {
        let name = backgroundFilename(for: kind)
        let defaultsKey = bgDefaultsKey(for: frameKey(for: kind))
        if let data, !data.isEmpty {
            UserDefaults.standard.set(data, forKey: defaultsKey)
            sharedDefaults.set(data, forKey: defaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
            sharedDefaults.removeObject(forKey: defaultsKey)
        }
        for dir in assetDirectories {
            let url = dir.appendingPathComponent(name)
            if let data, !data.isEmpty {
                try? data.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        var style = loadStyleConfig()
        let key = frameKey(for: kind)
        if data == nil || data?.isEmpty == true {
            style.frames.removeValue(forKey: key)
        } else {
            style.frames[key] = WidgetPhotoFrame()
        }
        style.revision += 1
        saveStyleConfig(style)
        return style.revision
    }

    @discardableResult
    static func savePhotoFrame(_ frame: WidgetPhotoFrame, for kind: Int?) -> Int {
        var style = loadStyleConfig()
        style.frames[frameKey(for: kind)] = frame.clamped
        style.revision += 1
        saveStyleConfig(style)
        return style.revision
    }

    static func exactPhotoFrame(for kind: Int?) -> WidgetPhotoFrame {
        let style = loadStyleConfig()
        return (style.frames[frameKey(for: kind)] ?? WidgetPhotoFrame()).clamped
    }

    static func photoFrame(for kind: Int) -> WidgetPhotoFrame {
        let style = loadStyleConfig()
        if hasCustomBackground(for: kind), let own = style.frames[String(kind)] {
            return own.clamped
        }
        if hasCustomBackground(for: nil), let shared = style.frames["all"] {
            return shared.clamped
        }
        return WidgetPhotoFrame()
    }

    static func hasCustomBackground(for kind: Int?) -> Bool {
        let name = backgroundFilename(for: kind)
        for dir in assetDirectories {
            let url = dir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return true }
        }
        if let data = UserDefaults.standard.data(forKey: bgDefaultsKey(for: frameKey(for: kind))), !data.isEmpty {
            return true
        }
        return false
    }

    static func loadBackgroundData(for kind: Int) -> Data? {
        let specific = backgroundFilename(for: kind)
        for dir in assetDirectories {
            let url = dir.appendingPathComponent(specific)
            if let data = try? Data(contentsOf: url), !data.isEmpty { return data }
        }
        if let data = sharedDefaults.data(forKey: bgDefaultsKey(for: String(kind))), !data.isEmpty { return data }
        let sharedAll = backgroundFilename(for: nil)
        for dir in assetDirectories {
            let url = dir.appendingPathComponent(sharedAll)
            if let data = try? Data(contentsOf: url), !data.isEmpty { return data }
        }
        if let data = sharedDefaults.data(forKey: bgDefaultsKey(for: "all")), !data.isEmpty { return data }
        return nil
    }

    static func loadExactBackgroundData(for kind: Int?) -> Data? {
        let name = backgroundFilename(for: kind)
        for dir in assetDirectories {
            let url = dir.appendingPathComponent(name)
            if let data = try? Data(contentsOf: url), !data.isEmpty { return data }
        }
        if let data = sharedDefaults.data(forKey: bgDefaultsKey(for: frameKey(for: kind))), !data.isEmpty { return data }
        // Nowhere to write a shared container (sideloaded build): the "all" backdrop still applies.
        if kind != nil {
            let shared = backgroundFilename(for: nil)
            for dir in assetDirectories {
                let url = dir.appendingPathComponent(shared)
                if let data = try? Data(contentsOf: url), !data.isEmpty { return data }
            }
            if let data = sharedDefaults.data(forKey: bgDefaultsKey(for: "all")), !data.isEmpty { return data }
        }
        return nil
    }

    /// UserDefaults the widget extension and the app both see. Falls back to the app's own
    /// defaults when the shared group container was stripped by a sideload signer.
    static var sharedDefaults: UserDefaults {
        if sharedContainer != nil, let suite = UserDefaults(suiteName: group) { return suite }
        return .standard
    }

    static func provisionedGroups(in data: Data) -> [String] {
        var payload = data
        if let start = data.range(of: Data("<plist".utf8)),
           let end = data.range(of: Data("</plist>".utf8)),
           start.lowerBound < end.upperBound {
            payload = Data(data[start.lowerBound..<end.upperBound])
        }
        guard let raw = try? PropertyListSerialization.propertyList(from: payload, options: [], format: nil),
              let profile = raw as? [String: Any],
              let entitlements = profile["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else { return [] }
        return Array(Set(groups.filter { $0.hasPrefix("group.") && $0.contains("app.asechka.") && !$0.contains("*") })).sorted()
    }

    static var preview: Self {
        var v = Self()
        v.quotes = ["Every ordinary day feels a little brighter with you."]
        v.asnat = 128; v.youssef = 116
        v.lastAsnat = "2026-10-27T17:20:00Z"; v.lastYoussef = "2026-10-27T17:24:00Z"
        v.ledger = [SharedHeartStreak.day(Date()): ["asechka": 12, "me": 8]]
        v.since = Date().addingTimeInterval(-49 * 86400 - 3 * 3600 - 24 * 60).timeIntervalSince1970
        v.startedTalkingAt = "2026-09-27"
        v.partnerName = "Youssef"; v.partnerMoodId = "miss-you"; v.partnerMoodSymbol = "🥺"; v.partnerMoodLabel = "Missing you"
        v.partnerMoodSentAt = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-1200))
        v.partnerVibe = "🥺 Youssef · Missing you"
        v.partnerStatus = "💬 Youssef: “Thinking of you all day”"
        v.ownName = "Asnat"
        v.pinnedNoteText = "Always my favorite place to come home to."
        v.pinnedNoteAuthor = "Youssef"
        v.pinnedNoteAt = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3600))
        v.songTitle = "Lover"
        v.songArtist = "Taylor Swift"
        v.songNote = "Reminds me of our late night calls"
        v.songActor = "youssef"
        v.saved = Date().timeIntervalSince1970
        return v
    }

    static var seededDefault: Self {
        var v = Self()
        v.quotes = [
            "Every ordinary day feels a little brighter with you.",
            "You are my favorite notification and my favorite quiet place.",
            "A little life, a lot of love — always us ♡"
        ]
        v.asnat = 12854; v.youssef = 42117
        v.todayAsnat = 11; v.todayYoussef = 8
        v.lastAsnat = "2026-12-02T01:50:16.293Z"; v.lastYoussef = "2026-12-02T01:45:33.645Z"
        v.days = 50; v.lives = 2; v.todayComplete = true
        v.policyStarted = "2026-10-12"; v.policySeed = "2026-11-30"; v.seedDays = 50
        let today = SharedHeartStreak.day(Date())
        v.day = today
        v.ledger = [
            "2026-11-29": ["me": 19, "asechka": 14],
            "2026-11-30": ["me": 29, "asechka": 12],
            "2026-12-01": ["me": 8, "asechka": 11],
            today: ["me": 8, "asechka": 11]
        ]
        v.since = 1792184460
        v.startedTalkingAt = "2026-09-27"
        v.saved = Date().timeIntervalSince1970
        return v
    }

    private static let widgetTokenFilename = "widget-token.txt"
    private static let widgetTokenDefaultsKey = "asechka.widget.token"

    static func saveWidgetToken(_ token: String?) {
        let trimmed = (token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            clearWidgetToken()
            return
        }
        UserDefaults.standard.set(trimmed, forKey: widgetTokenDefaultsKey)
        sharedDefaults.set(trimmed, forKey: widgetTokenDefaultsKey)
        let data = Data(trimmed.utf8)
        for dir in assetDirectories {
            let url = dir.appendingPathComponent(widgetTokenFilename)
            try? data.write(to: url, options: .atomic)
        }
    }

    static func loadWidgetToken() -> String? {
        for dir in assetDirectories {
            let url = dir.appendingPathComponent(widgetTokenFilename)
            if let data = try? Data(contentsOf: url),
               let token = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !token.isEmpty {
                return token
            }
        }
        if let token = (sharedDefaults.string(forKey: widgetTokenDefaultsKey) ?? UserDefaults.standard.string(forKey: widgetTokenDefaultsKey))?.trimmingCharacters(in: .whitespacesAndNewlines),
           !token.isEmpty {
            return token
        }
        return nil
    }

    static func clearWidgetToken() {
        UserDefaults.standard.removeObject(forKey: widgetTokenDefaultsKey)
        sharedDefaults.removeObject(forKey: widgetTokenDefaultsKey)
        for dir in assetDirectories {
            let url = dir.appendingPathComponent(widgetTokenFilename)
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func load() -> Self {
        let style = loadStyleConfig()
        if let url = storageURL, let data = try? Data(contentsOf: url), var value = try? JSONDecoder().decode(Self.self, from: data), value.saved > 0 {
            value.backgroundDim = style.dim
            value.backgroundRevision = style.revision
            return value
        }
        if let data = sharedDefaults.data(forKey: "asechka.widget.cached") ?? UserDefaults.standard.data(forKey: "asechka.widget.cached"), var value = try? JSONDecoder().decode(Self.self, from: data), value.saved > 0 {
            value.backgroundDim = style.dim
            value.backgroundRevision = style.revision
            return value
        }
        var fallback = seededDefault
        fallback.backgroundDim = style.dim
        fallback.backgroundRevision = style.revision
        return fallback
    }

    static func clearLocalCache() {
        UserDefaults.standard.removeObject(forKey: "asechka.widget.cached")
        sharedDefaults.removeObject(forKey: "asechka.widget.cached")
    }

    static func saveLocalCache(_ value: Self) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: "asechka.widget.cached")
            sharedDefaults.set(data, forKey: "asechka.widget.cached")
        }
    }

    static func time(_ value: String) -> String {
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = iso.date(from: value) ?? ISO8601DateFormatter().date(from: value) else { return "No hearts yet" }
        return stamp(date)
    }

    static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "MMM d · h:mm a"
        return f.string(from: date) + " ET"
    }

    static func number(_ value: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }
}
