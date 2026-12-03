import Foundation
import WidgetKit

struct WidgetSnapshot:Codable {
    static let group="group.app.asechka.shared"
    var actor="asnat"
    var quotes:[String]=[]
    var asnat=0;var youssef=0;var todayAsnat=0;var todayYoussef=0
    var lastAsnat="";var lastYoussef=""
    var days=0;var lives=0;var todayComplete=false
    var ledger:[String:[String:Int]]=[:]
    var policyStarted="2026-10-12";var policySeed="2026-10-25";var seedDays=13
    var since:Double=0;var saved:Double=0;var day=""
    var partnerVibe="";var partnerStatus=""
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
        ledger = try c.decodeIfPresent([String:[String:Int]].self, forKey: .ledger) ?? [:]
        policyStarted = try c.decodeIfPresent(String.self, forKey: .policyStarted) ?? "2026-10-12"
        policySeed = try c.decodeIfPresent(String.self, forKey: .policySeed) ?? "2026-10-25"
        seedDays = try c.decodeIfPresent(Int.self, forKey: .seedDays) ?? 13
        since = try c.decodeIfPresent(Double.self, forKey: .since) ?? 0
        saved = try c.decodeIfPresent(Double.self, forKey: .saved) ?? 0
        day = try c.decodeIfPresent(String.self, forKey: .day) ?? ""
        partnerVibe = try c.decodeIfPresent(String.self, forKey: .partnerVibe) ?? ""
        partnerStatus = try c.decodeIfPresent(String.self, forKey: .partnerStatus) ?? ""
    }
    private static let sharedContainer:URL? = {
        var groups=[group]
        // Sideload signers may rename the requested group. Read only this bundle's profile;
        // iOS still decides which containers the signed app/extension may access.
        if let profile=Bundle.main.url(forResource:"embedded",withExtension:"mobileprovision"),let data=try? Data(contentsOf:profile){groups += provisionedGroups(in:data)}
        for name in groups {
            if let url=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:name),FileManager.default.isWritableFile(atPath:url.path){return url}
        }
        return nil
    }()
    static var storageURL:URL? { sharedContainer?.appendingPathComponent("widgets.json") }
    static func provisionedGroups(in data:Data)->[String] {
        var payload=data
        if let start=data.range(of:Data("<plist".utf8)),let end=data.range(of:Data("</plist>".utf8)),start.lowerBound<end.upperBound {payload=Data(data[start.lowerBound..<end.upperBound])}
        guard let raw=try? PropertyListSerialization.propertyList(from:payload,options:[],format:nil),let profile=raw as? [String:Any],let entitlements=profile["Entitlements"] as? [String:Any],let groups=entitlements["com.apple.security.application-groups"] as? [String]else{return []}
        // Some signers replace the requested identifier with the containing app's
        // bundle identifier (for example group.app.asechka.ios.<team>).
        // Only use Asechka groups actually allowed by this bundle's own profile.
        return Array(Set(groups.filter{$0.hasPrefix("group.") && $0.contains("app.asechka.") && !$0.contains("*")})).sorted()
    }
    static var preview:Self {
        var v=Self();v.quotes=["Every ordinary day feels a little brighter with you."];v.asnat=128;v.youssef=116
        v.lastAsnat="2026-10-27T17:20:00Z";v.lastYoussef="2026-10-27T17:24:00Z"
        v.ledger=[SharedHeartStreak.day(Date()):["asechka":12,"me":8]]
        v.since=Date().addingTimeInterval(-12*86400-3*3600-24*60).timeIntervalSince1970
        v.saved=Date().timeIntervalSince1970;return v
    }
    static var seededDefault:Self {
        var v=Self()
        v.quotes=[
            "Every ordinary day feels a little brighter with you.",
            "You are my favorite notification and my favorite quiet place.",
            "A little life, a lot of love — always us ♡"
        ]
        v.asnat=12854;v.youssef=42117
        v.todayAsnat=11;v.todayYoussef=8
        v.lastAsnat="2026-12-02T01:50:16.293Z";v.lastYoussef="2026-12-02T01:45:33.645Z"
        v.days=50;v.lives=2;v.todayComplete=true
        v.policyStarted="2026-10-12";v.policySeed="2026-11-30";v.seedDays=50
        let today=SharedHeartStreak.day(Date())
        v.day=today
        v.ledger=[
            "2026-11-29":["me":19,"asechka":14],
            "2026-11-30":["me":29,"asechka":12],
            "2026-12-01":["me":8,"asechka":11],
            today:["me":8,"asechka":11]
        ]
        v.since=1792184460
        v.saved=Date().timeIntervalSince1970
        return v
    }
    static func load()->Self {
        if let url=storageURL,let data=try? Data(contentsOf:url),let value=try? JSONDecoder().decode(Self.self,from:data),value.saved>0 {
            return value
        }
        if let data=UserDefaults.standard.data(forKey:"asechka.widget.cached"),let value=try? JSONDecoder().decode(Self.self,from:data),value.saved>0 {
            return value
        }
        return seededDefault
    }
    static func saveLocalCache(_ value:Self) {
        if let data=try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data,forKey:"asechka.widget.cached")
        }
    }
    static func time(_ value:String)->String {
        let iso=ISO8601DateFormatter();iso.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        guard let date=iso.date(from:value) ?? ISO8601DateFormatter().date(from:value)else{return "No hearts yet"}
        return stamp(date)
    }
    static func stamp(_ date:Date)->String {let f=DateFormatter();f.locale=Locale(identifier:"en_US");f.timeZone=TimeZone(identifier:"America/New_York");f.dateFormat="MMM d · h:mm a";return f.string(from:date)+" ET"}
    static func number(_ value:Int)->String{let f=NumberFormatter();f.locale=Locale(identifier:"en_US");f.numberStyle = .decimal;return f.string(from:NSNumber(value:value)) ?? String(value)}
}
