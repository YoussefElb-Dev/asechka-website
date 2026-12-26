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

    // A profile lists what the signer can request. Only iOS can grant a container.
    // Both processes use the containing app ID, never the .widgets bundle ID.
    static func groupCandidates(phoneID: String?, phone: [String]?, widget: [String]?) -> [String] {
        var preferred = [group]
        if let id = phoneID, !id.isEmpty, !id.contains("*") { preferred.append("group." + id) }
        // Store installs and some signers omit embedded profiles. In that case
        // the system container lookup still works for a known identifier.
        guard let known = phone ?? widget else { return preferred }
        let common = Set(known).intersection(widget ?? known)
        let matches = common.filter { $0.hasPrefix("group.") && $0.contains(".app.asechka.") && !$0.contains("*") }
        let first = (phone != nil && widget != nil) ? preferred.filter { common.contains($0) } : preferred
        return first + matches.subtracting(preferred).sorted()
    }

    private static let candidates: [String] = {
        let main = Bundle.main.bundleURL
        let isWidget = main.pathExtension == "appex"
        let app = isWidget ? main.deletingLastPathComponent().deletingLastPathComponent() : main
        let widget = isWidget ? main : app.appendingPathComponent("PlugIns/AsechkaWidgets.appex")
        func groups(_ bundle: URL) -> [String]? {
            guard let data = try? Data(contentsOf: bundle.appendingPathComponent("embedded.mobileprovision")) else { return nil }
            return profileGroups(in: data)
        }
        return groupCandidates(phoneID: Bundle(url: app)?.bundleIdentifier,
                               phone: groups(app), widget: groups(widget))
    }()

    // A failed directory permission preflight used to disable sharing for the
    // lifetime of the process. Ask iOS for the URL and handle actual write errors.
    private static let sharing: (name: String, url: URL)? = {
        for name in candidates {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) {
                return (name, url)
            }
        }
        return nil
    }()

    static var sharedContainer: URL? { sharing?.url }
    static var sharedGroupName: String? { sharing?.name }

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
        #if WIDGET_EXTENSION
        // Never let an extension-private copy shadow a change or a removal by the phone.
        if let shared = sharedContainer { return [shared] }
        #endif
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
        if let data = sharedDefaults.data(forKey: "asechka.widget.style"),
           let cfg = try? JSONDecoder().decode(WidgetStyleConfig.self, from: data) {
            if best == nil || cfg.revision > best!.revision { best = cfg }
        }
        return best ?? WidgetStyleConfig()
    }

    // A server response is a fallback for this entry only. The phone owns the
    // shared selection, so a slow GET cannot remove or replace a local edit.
    struct Backdrop {
        let data: Data?
        let frame: WidgetPhotoFrame
        let dim: Double
    }

    static func resolveBackdrop(kind: Int, style: WidgetStyleConfig, read: (Int?) -> Data?) -> Backdrop {
        if let data = read(kind), !data.isEmpty {
            return Backdrop(data: data, frame: (style.frames[String(kind)] ?? WidgetPhotoFrame()).clamped, dim: style.dim)
        }
        if let data = read(nil), !data.isEmpty {
            return Backdrop(data: data, frame: (style.frames["all"] ?? WidgetPhotoFrame()).clamped, dim: style.dim)
        }
        return Backdrop(data: nil, frame: WidgetPhotoFrame(), dim: style.dim)
    }

    static func backdrop(for kind: Int) -> Backdrop {
        resolveBackdrop(kind: kind, style: loadStyleConfig(), read: loadExactBackgroundData(for:))
    }

    // Written by the extension only after it decodes a matching shared photo.
    // A receipt confirms delivery to WidgetKit, not when iOS renders the timeline.
    static func photoReceipt(kind: Int, revision: Int, build: String) -> String {
        "widget-photo-read-" + String(kind) + "-" + build + "-" + String(revision)
    }

    static func photoReadKey(for kind: Int, revision: Int) -> String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return photoReceipt(kind: kind, revision: revision, build: build)
    }

    static func recordPhotoRead(kind: Int, revision: Int) {
        guard sharedContainer != nil else { return }
        let key = "asechka.widget.last-photo." + String(kind)
        let value = photoReadKey(for: kind, revision: revision)
        if sharedDefaults.string(forKey: key) != value { sharedDefaults.set(value, forKey: key) }
    }

    static func didReadPhoto(kind: Int, revision: Int) -> Bool {
        guard sharedContainer != nil else { return false }
        return sharedDefaults.string(forKey: "asechka.widget.last-photo." + String(kind)) == photoReadKey(for: kind, revision: revision)
    }

    /// Re-export choices made before the signer granted the shared container.
    /// Copy image bytes before publishing the framing metadata or requesting a reload.
    static func publishBackgrounds(to directory: URL, style: WidgetStyleConfig, read: (Int?) -> Data?) throws {
        let targets: [Int?] = [nil] + (0..<10).map { Optional($0) }
        for target in targets {
            let url = directory.appendingPathComponent(backgroundFilename(for: target))
            if let bytes = read(target), !bytes.isEmpty {
                if (try? Data(contentsOf: url)) != bytes { try bytes.write(to: url, options: .atomic) }
            } else if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        }
        let encoded = try JSONEncoder().encode(style)
        try encoded.write(to: directory.appendingPathComponent("widget-style.json"), options: .atomic)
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

    static func photoFrame(for kind: Int) -> WidgetPhotoFrame { backdrop(for: kind).frame }

    static func hasCustomBackground(for kind: Int?) -> Bool { loadExactBackgroundData(for: kind) != nil }

    static func loadBackgroundData(for kind: Int) -> Data? { backdrop(for: kind).data }

    /// Exact means only this slot. A shared photo is never uploaded as a custom override.
    static func loadExactBackgroundData(for kind: Int?) -> Data? {
        let name = backgroundFilename(for: kind)
        for dir in assetDirectories {
            if let data = try? Data(contentsOf: dir.appendingPathComponent(name)), !data.isEmpty { return data }
        }
        let key = bgDefaultsKey(for: frameKey(for: kind))
        if let data = sharedDefaults.data(forKey: key), !data.isEmpty { return data }
        #if !WIDGET_EXTENSION
        if let data = UserDefaults.standard.data(forKey: key), !data.isEmpty { return data }
        #endif
        return nil
    }

    /// UserDefaults the widget extension and the app both see. Falls back to the app's own
    /// defaults when the shared group container was stripped by a sideload signer.
    static var sharedDefaults: UserDefaults {
        if let name = sharedGroupName, let suite = UserDefaults(suiteName: name) { return suite }
        return .standard
    }

    private static func profileGroups(in data: Data) -> [String]? {
        var payload = data
        if let start = data.range(of: Data("<plist".utf8)),
           let end = data.range(of: Data("</plist>".utf8)),
           start.lowerBound < end.upperBound {
            payload = Data(data[start.lowerBound..<end.upperBound])
        }
        guard let raw = try? PropertyListSerialization.propertyList(from: payload, options: [], format: nil),
              let profile = raw as? [String: Any],
              let entitlements = profile["Entitlements"] as? [String: Any] else { return nil }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    static func provisionedGroups(in data: Data) -> [String] {
        guard let groups = profileGroups(in: data) else { return [] }
        return groupCandidates(phoneID: nil, phone: groups, widget: groups)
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
        if let token = (sharedDefaults.string(forKey: widgetTokenDefaultsKey))?.trimmingCharacters(in: .whitespacesAndNewlines),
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
        if let data = sharedDefaults.data(forKey: "asechka.widget.cached"), var value = try? JSONDecoder().decode(Self.self, from: data), value.saved > 0 {
            value.backgroundDim = style.dim
            value.backgroundRevision = style.revision
            return value
        }
        var fallback = Self()
        fallback.backgroundDim = style.dim
        fallback.backgroundRevision = style.revision
        return fallback
    }

    // Only a real extension timeline can acknowledge a shared snapshot.
    private static let readKey = "asechka.widget.snapshot-read-build"
    private static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }
    static var didReadSnapshot: Bool {
        sharedContainer != nil && !build.isEmpty && sharedDefaults.string(forKey: readKey) == build
    }

    #if WIDGET_EXTENSION
    static func recordSnapshotRead() {
        guard sharedContainer != nil, !didReadSnapshot else { return }
        sharedDefaults.set(build, forKey: readKey)
    }
    #endif

    static func clearLocalCache() {
        sharedDefaults.removeObject(forKey: readKey)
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
