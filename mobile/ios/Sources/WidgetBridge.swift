import Foundation
import WidgetKit

@MainActor enum WidgetBridge {
    static var extensionPresent:Bool {
        guard let folder=Bundle.main.builtInPlugInsURL,let urls=try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)else{return false}
        return urls.contains { url in
            guard url.pathExtension=="appex",let bundle=Bundle(url:url),let extensionInfo=bundle.object(forInfoDictionaryKey:"NSExtension") as? [String:Any]else{return false}
            return extensionInfo["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
        }
    }
    static var sharedDataAvailable:Bool { WidgetSnapshot.storageURL != nil }
    static func refresh(_ store:UniverseStore){save(store);WidgetCenter.shared.reloadAllTimelines()}
    private static var previous:Data?
    private static var lastReload=Date.distantPast
    private static var reload:Task<Void,Never>?
    static func save(_ store:UniverseStore){
        guard store.unlocked else{return}
        var value=WidgetSnapshot();value.actor=store.actor;value.quotes=store.memories.quotes.compactMap(\.text)
        value.asnat=store.heartDays.values.reduce(0){$0+($1["asechka"] ?? 0)};value.youssef=store.heartDays.values.reduce(0){$0+($1["me"] ?? 0)}
        value.day=HeartLedger.day();value.todayAsnat=store.heartDays[value.day]?["asechka"] ?? 0;value.todayYoussef=store.heartDays[value.day]?["me"] ?? 0
        value.ledger=store.heartDays;value.policyStarted=store.heartStreakPolicy["startedOn"] as? String ?? "2026-10-12";value.policySeed=store.heartStreakPolicy["seededThrough"] as? String ?? "2026-11-30";value.seedDays=store.heartStreakPolicy["seedDays"] as? Int ?? 50
        value.lastAsnat=store.hearts["asechka"] ?? "";value.lastYoussef=store.hearts["me"] ?? ""
        let streak=store.sharedHeartStreak();value.days=streak.days;value.lives=streak.lives;value.todayComplete=streak.todayComplete
        value.since=BookDates.instant((store.keepsakes["since"] as? [String:Any])?["startedAt"] as? String ?? "")?.timeIntervalSince1970 ?? 1792184460
        let otherKey = store.actor == "asnat" ? "me" : "asechka"
        if let vibe = store.heartVibes[otherKey], !vibe.label.isEmpty {
            let fresh = BookDates.instant(vibe.sentAt).map { Date().timeIntervalSince($0) <= 24 * 3600 } ?? true
            if fresh { value.partnerVibe = "\(vibe.symbol) \(store.partner): \(vibe.label)" }
        }
        if let note = store.statusNotes[otherKey], !note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let fresh = BookDates.instant(note.sentAt).map { Date().timeIntervalSince($0) <= 24 * 3600 } ?? true
            if fresh { value.partnerStatus = "💬 \(store.partner): “\(note.text.trimmingCharacters(in: .whitespacesAndNewlines))”" }
        }
        // Reload only for meaningful changes; never spend WidgetKit's budget on every tap.
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        guard let comparison=try? encoder.encode(value),comparison != previous else{return};previous=comparison;value.saved=Date().timeIntervalSince1970
        WidgetSnapshot.saveLocalCache(value)
        if let url=WidgetSnapshot.storageURL,let data=try? encoder.encode(value){try? data.write(to:url,options:.atomic)}
        if Date().timeIntervalSince(lastReload)>=30{lastReload=Date();WidgetCenter.shared.reloadAllTimelines()}else if reload==nil{reload=Task{do{try await Task.sleep(nanoseconds:30_000_000_000)}catch{return};lastReload=Date();WidgetCenter.shared.reloadAllTimelines();reload=nil}}
    }
    static func clear(){reload?.cancel();reload=nil;if let url=WidgetSnapshot.storageURL{try? FileManager.default.removeItem(at:url)};previous=nil;WidgetCenter.shared.reloadAllTimelines()}
}
