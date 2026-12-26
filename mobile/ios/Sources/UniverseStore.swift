import Foundation
import SwiftUI
import CryptoKit
import Network
import UserNotifications

struct ServerError: LocalizedError {
    let message:String
    let status:Int
    var errorDescription:String? {message}
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {completionHandler(nil)}
}
@MainActor final class HeartTapCounter: ObservableObject {
    @Published private(set) var pendingByKey:[String:Int]=[:]
    @Published private(set) var totalBonus:Int=0
    func add(key:String,count:Int){
        pendingByKey[key,default:0]+=count
        totalBonus+=count
    }
    func count(from:String,day:String)->Int {
        pendingByKey[from+"|"+day] ?? 0
    }
    func reset(){
        if !pendingByKey.isEmpty { pendingByKey=[:] }
        if totalBonus != 0 { totalBonus=0 }
    }
}
@MainActor final class UniverseStore: ObservableObject {
    let games = GamesStore()
    let heartCounter = HeartTapCounter()
    lazy var liveLocation=LiveLocationModel(universe:self)
    static let site="https://asechka-website.youssef-elboraei-2010.workers.dev"
    @Published var actor=UserDefaults.standard.string(forKey:"person") ?? ""
    @Published var unlocked=false
    @Published private(set) var requiresCode=false
    @Published var doorError:String?
    @Published private(set) var biometricEnabled=false
    @Published var alertsEnabled=UserDefaults.standard.bool(forKey:"alerts-enabled")
    private var biometricPrompt=false
    private var accessEpoch=0
    @Published var memories=Memories()
    @Published var songs:[Song]=[]
    @Published var momentSong:Song?
    @Published var wishes:[Wish]=[]
    @Published var journal:[String:Any]=[:]
    @Published var keepsakes:[String:Any]=[:]
    @Published var translations:[Translation]=[]
    @Published var pending:[PendingChange]=[]
    @Published var message="Opening our little universe…"
    @Published var online=true
    @Published var busy=false
    @Published var error:String?
    @Published var toast:String?
    private var toastTask:Task<Void,Never>?
    @Published var bookmarks:Set<String>=[]
    @Published var hearts:[String:String]=[:]
    @Published var heartVibes:[String:HeartVibeInfo]=[:]
    @Published var statusNotes:[String:StatusNoteInfo]=[:]
    @Published var nudges:[String:NudgeInfo]=[:]
    @Published var liveConnected=false
    @Published var heartDays:[String:[String:Int]]=[:]
    @Published var heartStreakPolicy:[String:Any]=[:]
    @Published var serverHeartDay=""
    @Published var dailyPrompt:DailyPromptState?
    @Published var pinnedNote:LittleMessage?
    @Published var dateIdeas:[DateIdea]=[]
    @Published var dateSpin:DateSpin?
    @Published var voiceNotes:[VoiceNote]=[]
    @Published var monthlyRecap:MonthlyRecap?
    @Published var throwbackText=""
    @Published var throwbackLabel=""
    private var serverHeartAsOf:Date?
    private var refreshingHearts=false
    private var togetherEtag=""
    private var verifiedMedia:Set<String>=[]
    private var streakCacheKey=""
    private var streakCache:SharedHeartStreak?
    @Published var lastSyncedAt:Date? = {
        let t=UserDefaults.standard.double(forKey:"last-synced-at")
        return t>0 ? Date(timeIntervalSince1970:t) : nil
    }()
    @Published var availableUpdateVersion:String?
    @Published var availableUpdateNotes:String?
    @Published var acknowledgedEvents: Set<String> = []
    private var lastUpdateCheck=Date.distantPast
    private var lastPartnerHeartSeen=""
    private var lastNoteSeen=""
    private var lastPromptSeen=""
    private var lastNudgeSeen=""
    private var lastVoiceSeen=""
    private var lastSpinSeen=""
    private var liveSocketTask:URLSessionWebSocketTask?
    private var liveLoopTask:Task<Void,Never>?
    func showToast(_ text:String) {
        toastTask?.cancel()
        toast=text
        toastTask=Task {
            try? await Task.sleep(nanoseconds:2_200_000_000)
            guard !Task.isCancelled else { return }
            toast=nil
        }
    }
    var lastSyncedLabel:String {
        guard let date=lastSyncedAt else{return "Not synced yet"}
        if Date().timeIntervalSince(date) < 15 { return "Synced just now" }
        let formatter=RelativeDateTimeFormatter(); formatter.unitsStyle = .short
        return "Synced " + formatter.localizedString(for: date, relativeTo: Date())
    }
    private func loadNotificationMarkers() {
        guard !actor.isEmpty else { lastPartnerHeartSeen=""; lastNoteSeen=""; lastPromptSeen=""; lastNudgeSeen=""; return }
        lastPartnerHeartSeen=UserDefaults.standard.string(forKey:"notif-last-heart-"+actor) ?? ""
        lastNoteSeen=UserDefaults.standard.string(forKey:"notif-last-note-"+actor) ?? ""
        lastPromptSeen=UserDefaults.standard.string(forKey:"notif-last-prompt-"+actor) ?? ""
        lastNudgeSeen=UserDefaults.standard.string(forKey:"notif-last-nudge-"+actor) ?? ""
        lastVoiceSeen=UserDefaults.standard.string(forKey:"notif-last-voice-"+actor) ?? ""
        lastSpinSeen=UserDefaults.standard.string(forKey:"notif-last-spin-"+actor) ?? ""
    }
    func sharedHeartStreak(at date:Date=Date())->SharedHeartStreak {
        let today=online && !serverHeartDay.isEmpty && abs(date.timeIntervalSince(serverHeartAsOf ?? .distantPast))<90 ? serverHeartDay:HeartLedger.day(date)
        let activeDays=heartDays.keys.filter{(heartDays[$0]?["me"] ?? 0)>0 || (heartDays[$0]?["asechka"] ?? 0)>0}.sorted().joined(separator:",")
        let key="\(today)|\(heartStreakPolicy["startedOn"] ?? "")|\(heartStreakPolicy["seededThrough"] ?? "")|\(heartStreakPolicy["seedDays"] ?? 13)|\(activeDays)"
        if key==streakCacheKey,let result=streakCache{return result}
        let result=SharedHeartStreak.calculate(heartDays,policy:heartStreakPolicy,today:today)
        streakCacheKey=key;streakCache=result;return result
    }
    func setAlerts(_ enabled:Bool)async {
        if !enabled { alertsEnabled=false; UserDefaults.standard.set(false,forKey:"alerts-enabled"); return }
        do {
            let granted=try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound,.badge])
            alertsEnabled=granted; UserDefaults.standard.set(granted,forKey:"alerts-enabled")
            if granted { await registerNativePushDevice() }
            if !granted { self.error="Notifications are off in Settings. Turn them on to get partner heart & Love Jar alerts." }
        } catch { alertsEnabled=false; UserDefaults.standard.set(false,forKey:"alerts-enabled") }
    }
    func registerNativePushDevice(token:String?=nil)async {
        guard unlocked,!locked,online,!cookie.isEmpty,!actor.isEmpty else{return}
        let deviceId:String
        if let token,!token.isEmpty { deviceId=token }
        else if let existing=UserDefaults.standard.string(forKey:"native-push-device-id"),!existing.isEmpty { deviceId=existing }
        else { deviceId="ios-"+UUID().uuidString.lowercased(); UserDefaults.standard.set(deviceId,forKey:"native-push-device-id") }
        let payload:[String:Any]=["action":"registerDevice","actor":actor,"platform":"ios","token":deviceId]
        if let body=try? JSONSerialization.data(withJSONObject:payload) {
            _ = try? await request("/api/push",body:body)
        }
    }
    private func notifyLocal(id:String,title:String,body:String) {
        guard alertsEnabled,!actor.isEmpty else{return}
        let content=UNMutableNotificationContent()
        content.title=title; content.body=body; content.sound = .default
        let req=UNNotificationRequest(identifier:id,content:content,trigger:nil)
        UNUserNotificationCenter.current().add(req)
    }
    private func checkForPartnerNotifications() {
        guard !actor.isEmpty else{return}
        let otherKey=actor=="asnat" ? "me":"asechka"
        let otherActor=actor=="asnat" ? "youssef":"asnat"
        if let latest=hearts[otherKey],!latest.isEmpty {
            if !lastPartnerHeartSeen.isEmpty && latest>lastPartnerHeartSeen {
                let vibe=heartVibes[otherKey]
                let body=vibe != nil ? "\(partner) sent a heart: \(vibe!.symbol) \(vibe!.label)":"\(partner) is thinking of you ♡"
                notifyLocal(id:"heart-"+latest,title:"A little heart ♡",body:body)
            }
            if latest != lastPartnerHeartSeen {
                lastPartnerHeartSeen=latest
                UserDefaults.standard.set(latest,forKey:"notif-last-heart-"+actor)
            }
        }
        if let newest=littleMessages.last(where:{$0.from==otherActor}) {
            if !lastNoteSeen.isEmpty && newest.id != lastNoteSeen {
                notifyLocal(id:"note-"+newest.id,title:"New Love Jar note ♡",body:"From \(partner): \(newest.preview)")
            }
            if newest.id != lastNoteSeen {
                lastNoteSeen=newest.id
                UserDefaults.standard.set(newest.id,forKey:"notif-last-note-"+actor)
            }
        }
        if let prompt=dailyPrompt,let ans=prompt.answers[otherActor],ans.answered {
            let stamp=prompt.day+":"+(ans.answeredAt ?? "1")
            if !lastPromptSeen.isEmpty && stamp != lastPromptSeen {
                notifyLocal(id:"prompt-"+stamp,title:"Today’s question",body:"\(partner) answered today’s question. Open Asechka to see ♡")
            }
            if stamp != lastPromptSeen {
                lastPromptSeen=stamp
                UserDefaults.standard.set(stamp,forKey:"notif-last-prompt-"+actor)
            }
        }
        if let nudge=nudges[otherKey],!nudge.id.isEmpty {
            if !lastNudgeSeen.isEmpty && nudge.id != lastNudgeSeen {
                Touch.tap(true)
                showToast("A nudge from \(partner)")
                notifyLocal(id:"nudge-"+nudge.id,title:"💫 \(partner) nudged you!",body:nudge.text)
            }
            if nudge.id != lastNudgeSeen {
                lastNudgeSeen=nudge.id
                UserDefaults.standard.set(nudge.id,forKey:"notif-last-nudge-"+actor)
            }
        }
        if let newestVoice=voiceNotes.last(where:{$0.from==otherActor}) {
            if !lastVoiceSeen.isEmpty && newestVoice.id != lastVoiceSeen {
                notifyLocal(id:"voice-"+newestVoice.id,title:"🎙️ New voice note",body:"\(partner) left you a \(newestVoice.durationSec)s voice note ♡")
            }
            if newestVoice.id != lastVoiceSeen {
                lastVoiceSeen=newestVoice.id
                UserDefaults.standard.set(newestVoice.id,forKey:"notif-last-voice-"+actor)
            }
        }
        if let spin=dateSpin, let sid=spin.id, !sid.isEmpty, spin.pickedBy==otherActor {
            if !lastSpinSeen.isEmpty && sid != lastSpinSeen {
                notifyLocal(id:"spin-"+sid,title:"🎲 Tonight’s Date Spin",body:"\(partner) spun: \(spin.title) ♡")
            }
            if sid != lastSpinSeen {
                lastSpinSeen=sid
                UserDefaults.standard.set(sid,forKey:"notif-last-spin-"+actor)
            }
        }
    }
    @discardableResult private func saveTogether(_ data:Data)throws -> Bool {
        guard let incoming = try JSONSerialization.jsonObject(with: data) as? [String:Any] else { throw URLError(.cannotParseResponse) }
        let saved = vault.read("snapshot:/api/together")
        if let saved, let current = (try? JSONSerialization.jsonObject(with: saved)) as? [String:Any],
           !TogetherSnapshot.accepts(incoming, replacing: current) { return false }
        if canShareWithWatch, let token = incoming["widgetToken"] as? String, WatchSnapshot.matches(token, actor: actor) {
            WidgetSnapshot.saveWidgetToken(token)
        }
        if saved == data { return false }
        try vault.write("snapshot:/api/together",data)
        return true
    }
    func refreshSharedHearts()async {
        guard unlocked,!locked,!requiresCode,online,!cookie.isEmpty,!refreshingHearts,!refreshing else{return}
        guard heartTaps.isEmpty,heartCommit==nil,heartFlush==nil,!syncing,Date().timeIntervalSince(lastHeartTapAt)>=0.8 else{return}
        refreshingHearts=true;defer{refreshingHearts=false}
        let pendingBefore=pending.count
        await sync()
        let path=actor.isEmpty ? "/api/together":"/api/together?actor="+actor
        do {
            let tag=vault.exists("snapshot:/api/together") ? togetherEtag : ""
            let (data,nextTag)=try await requestConditional(path,etag:tag);guard !locked else{return}
            if let nextTag,!nextTag.isEmpty{togetherEtag=nextTag}
            let now=Date()
            UserDefaults.standard.set(now.timeIntervalSince1970,forKey:"last-synced-at")
            let changed:Bool
            if let data { changed=try saveTogether(data) } else { changed=false }
            if lastSyncedAt==nil || changed || now.timeIntervalSince(lastSyncedAt ?? .distantPast)>=10 {
                lastSyncedAt=now
            }
            if changed || pending.count != pendingBefore {
                restoreTogether(scheduleWidgets:true);checkForPartnerNotifications();status()
            }
        }catch{}
    }
    private var heartReceipts:Set<String>=[]
    @Published private var inFlightChange:String?
    private var sealedHearts:Set<String>=[]
    private var heartFlush:Task<Void,Never>?
    private var heartCommit:Task<Void,Never>?
    private var widgetSaveTask:Task<Void,Never>?
    private var lastHeartTapAt=Date.distantPast
    private var heartTaps:[String:Int]=[:]
    private var retryAfter=Date.distantPast
    @Published var littleMessages:[LittleMessage]=[]
    var incomingMessage:LittleMessage? {
        let closed=Set(vault.value("closed-messages",as:[String].self) ?? [])
        return littleMessages.first{$0.to==actor && $0.closedAt==nil && $0.text != nil && !closed.contains($0.id)}
    }
    func sendMessage(_ text:String,mode:String="once",pinned:Bool=false)throws {
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty,value.count<=1000 else{throw ServerError(message:"Write a little message, up to 1,000 characters.",status:400)}
        guard littleMessages.filter({$0.from==actor && $0.day==HeartLedger.day()}).count<3 else{throw ServerError(message:"Your three messages are sent. More at midnight Eastern. ♡",status:429)}
        try enqueue("/api/together",["action":"sendMessage","actor":actor,"text":value,"mode":mode,"pinned":pinned]);vault.remove("message-draft:"+actor)
    }
    func pinMessage(_ message:LittleMessage,pinned:Bool)throws {
        try enqueue("/api/together",["action":"pinMessage","actor":actor,"id":message.id,"pinned":pinned])
    }
    func closeMessage(_ message:LittleMessage)throws {
        try enqueue("/api/together",["action":"closeMessage","actor":actor,"id":message.id])
        var closed=Set(vault.value("closed-messages",as:[String].self) ?? []);closed.insert(message.id);try vault.save("closed-messages",Array(closed))
    }
    func answerPrompt(_ text:String)throws {
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let prompt = dailyPrompt, prompt.day == HeartLedger.day() else {
            throw ServerError(message:"Refresh for today’s question. Your draft is still here.",status:409)
        }
        guard !value.isEmpty,value.utf16.count<=400 else{throw ServerError(message:"Write a short answer, up to 400 characters.",status:400)}
        try enqueue("/api/together",["action":"answerPrompt","actor":actor,"text":value,"day":prompt.day])
    }
    func addCustomPrompt(_ text:String,forToday:Bool=false)throws {
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (3...240).contains(value.utf16.count) else{throw ServerError(message:"Write a question between 3 and 240 characters.",status:400)}
        try enqueue("/api/together",["action":"addCustomPrompt","actor":actor,"text":value,"forToday":forToday])
    }
    func removeCustomPrompt(_ id:String)throws {
        try enqueue("/api/together",["action":"removeCustomPrompt","actor":actor,"id":id])
    }
    func saveDateIdea(id:String?=nil,title:String,category:String,note:String,done:Bool,ratings:[String:Int]?=nil)throws {
        let cleanTitle=title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !cleanTitle.isEmpty,cleanTitle.count<=120 else{throw ServerError(message:"Give your date idea a title (up to 120 characters).",status:400)}
        var payload:[String:Any]=["action":"saveDateIdea","actor":actor,"title":cleanTitle,"category":category,"note":String(note.trimmingCharacters(in:.whitespacesAndNewlines).prefix(400)),"done":done]
        if let id,!id.isEmpty { payload["id"]=id }
        if let ratings { payload["ratings"]=ratings }
        try enqueue("/api/together",payload)
    }
    func removeDateIdea(_ id:String)throws {
        try enqueue("/api/together",["action":"removeDateIdea","actor":actor,"id":id])
    }
    func pickDateIdea(category:String="all")throws {
        try enqueue("/api/together",["action":"pickDateIdea","actor":actor,"category":category])
    }
    func sendVoiceNote(audioData:Data,durationSec:Int,caption:String="",mime:String="audio/mp4")throws {
        guard audioData.count>=64,audioData.count<=300_000 else{throw ServerError(message:"Keep your voice note between 1 and 60 seconds (under 300 KB).",status:400)}
        let dataUrl="data:\(mime);base64,"+audioData.base64EncodedString()
        let cleanCaption=String(caption.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120))
        try enqueue("/api/together",["action":"sendVoiceNote","actor":actor,"caption":cleanCaption,"durationSec":max(1,min(60,durationSec)),"audio":dataUrl])
    }
    func markVoiceNoteListened(_ id:String)throws {
        try enqueue("/api/together",["action":"markVoiceNoteListened","actor":actor,"id":id])
    }
    func removeVoiceNote(_ id:String)throws {
        try enqueue("/api/together",["action":"removeVoiceNote","actor":actor,"id":id])
    }
    func voiceAudio(id:String)async->Data? {
        let key="voice:"+id
        if let cached=vault.read(key) { return cached }
        guard online,!cookie.isEmpty else{return nil}
        do {
            let data=try await request("/api/together?voiceNote="+id)
            guard data.count>=64,data.count<=350_000 else{return nil}
            try? vault.write(key,data)
            return data
        } catch { return nil }
    }
    func setStatusNote(_ text:String)throws {
        let from=actor=="asnat" ? "asechka":"me"
        let clean=String(text.trimmingCharacters(in:.whitespacesAndNewlines).prefix(80))
        try enqueue("/api/together",["action":"setStatusNote","from":from,"text":clean])
    }
    func sendNudge(_ text:String="")throws {
        let from=actor=="asnat" ? "asechka":"me"
        let clean=String(text.trimmingCharacters(in:.whitespacesAndNewlines).prefix(80))
        try enqueue("/api/together",["action":"sendNudge","from":from,"text":clean.isEmpty ? "Thinking of you right now 💫" : clean])
    }
    func configureLiveSocket(active:Bool) {
        liveLoopTask?.cancel(); liveLoopTask=nil
        liveSocketTask?.cancel(with:.goingAway,reason:nil); liveSocketTask=nil
        liveConnected=false
        guard active,unlocked,!locked,!requiresCode,online,!cookie.isEmpty else{status();return}
        liveLoopTask=Task { [weak self] in
            while !Task.isCancelled {
                guard let self,self.unlocked,!self.locked,!self.requiresCode,self.online,!self.cookie.isEmpty else{break}
                await self.runLiveSocketCycle()
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds:3_500_000_000)
            }
        }
    }
    private func runLiveSocketCycle()async {
        let wsBase=Self.site.replacingOccurrences(of:"https://",with:"wss://").replacingOccurrences(of:"http://",with:"ws://")
        guard let url=URL(string:wsBase+"/api/together") else{return}
        var req=URLRequest(url:url)
        req.setValue(Self.site,forHTTPHeaderField:"Origin")
        req.setValue(cookie,forHTTPHeaderField:"Cookie")
        let task=session.webSocketTask(with:req)
        liveSocketTask=task
        task.resume()
        await refreshSharedHearts()
        defer {
            if liveSocketTask===task { liveSocketTask=nil;liveConnected=false;status() }
        }
        while !Task.isCancelled {
            do {
                let msg=try await task.receive()
                guard !Task.isCancelled,liveSocketTask===task else { break }
                if !liveConnected { liveConnected=true;status() }
                if case .string(let text)=msg, text.contains("\"sync\"") {
                    await refreshSharedHearts()
                }
            } catch {
                break
            }
        }
    }
    func setMomentSong(_ song:Song,note:String="")throws {
        let trimmed=String(note.trimmingCharacters(in:.whitespacesAndNewlines).prefix(240))
        try vault.save("song:\(song.trackId)",song)
        try enqueue("/api/music",["action":"setMoment","trackId":song.trackId,"note":trimmed,"actor":actor])
    }
    func clearMomentSong()throws {
        try enqueue("/api/music",["action":"clearMoment","expectedId":NSNull()])
    }
    @Published var dailyText=""
    @Published var cameraBadge="8 weekly shots · Sun 8pm ET"
    @Published var vaultBadge="Seal notes for later · Shared vault"
    private(set) var storageUnavailable=false
    let vault:Vault
    let isFixture: Bool
    private let session:URLSession
    private let monitor=NWPathMonitor()
    private var cookie=""
    var canShareWithWatch: Bool {
        !isFixture && unlocked && !locked && !requiresCode && !cookie.isEmpty && ["asnat", "youssef"].contains(actor)
    }
    private var refreshing=false
    private var syncing=false
    private var prefetching=false
    private var locked=false
    private var idMap:[String:String]=[:]
    var name:String {Post.name(actor)}
    var partner:String {actor=="asnat" ? "Youssef" : "Asnat"}
    init(previewFixture:Bool=false) {
        #if DEBUG
        let preview=previewFixture || ProcessInfo.processInfo.arguments.contains("--preview-fixture") || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        let preview=false
        #endif
        isFixture = preview
        do{vault=try preview ? Vault(directory:FileManager.default.temporaryDirectory.appendingPathComponent("Preview-"+UUID().uuidString),key:SymmetricKey(size:.bits256)):Vault()}
        catch{vault=Vault.unavailable(error);storageUnavailable=true}
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false;config.httpCookieStorage=nil;config.urlCache=nil
        config.timeoutIntervalForRequest=60;config.timeoutIntervalForResource=75
        session=URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        guard !storageUnavailable else{return}
        biometricEnabled=vault.value("biometric-enabled",as:Bool.self) ?? false
        if preview {
            actor="asnat";unlocked=true;online=false;alertsEnabled=false;lastSyncedAt=nil
            #if DEBUG
            seedOfflinePreview()
            #endif
            requiresCode=false
            let salt=UUID().uuidString;try? vault.save("offline-code",[salt,Self.verifier("123456",salt)])
            #if DEBUG
            if let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--games-play=") }),
               let url = Bundle.main.url(forResource: "games-native-layouts", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let rooms = try? JSONDecoder().decode([GamesRoom].self, from: data),
               var room = rooms.first(where: { $0.game == String(argument.dropFirst(13)) }) {
                if room.game == "drawing" {var state=room.state.object;state["deadline"] = .number(Date().timeIntervalSince1970*1000+80000);room.state = .object(state)}
                if room.game == "hangman" {
                    var state = room.state.object
                    state["setter"] = .int(1); state["turn"] = .int(0); state["word"] = .null
                    room.state = .object(state)
                }
                try? vault.save("games.rooms:asnat", [room]); try? vault.save("games.active:asnat", room.id)
            }
            if ProcessInfo.processInfo.arguments.contains("--incoming-message") {
                let letter:[String:Any]=["id":UUID().uuidString.lowercased(),"from":"youssef","to":"asnat","text":"A little love from Youssef, right here with you. Every ordinary moment is a little brighter because it is ours.","preview":"A little love from Youssef, right here with you. Every ordinary…","day":HeartLedger.day(),"createdAt":ISO8601DateFormatter().string(from:Date()),"closedAt":NSNull()]
                if let data=try? JSONSerialization.data(withJSONObject:["version":1,"bucketList":[],"hearts":["me":NSNull(),"asechka":NSNull()],"messages":[letter]]){try? vault.write("snapshot:/api/together",data)}
            }
            #endif
            try? vault.save("snapshot:/api/memories",memories)
            restore(); status(); return
        }
        cookie=vault.value("session",as:String.self) ?? ""
        locked=vault.value("locked",as:Bool.self) ?? false
        unlocked = !locked && vault.read("snapshot:/api/memories") != nil
        requiresCode=biometricEnabled && unlocked
        if vault.exists("outbox"), vault.value("outbox",as:[PendingChange].self) == nil {
            storageUnavailable=true; return // Never replace an unreadable outbox with an empty queue.
        }
        pending=vault.value("outbox",as:[PendingChange].self) ?? []
        for index in pending.indices where pending[index].error != nil {
            if let body=(try? JSONSerialization.jsonObject(with:pending[index].body)) as? [String:Any],pending[index].path=="/api/together",body["action"] as? String=="sendHeart"{pending[index].error=nil;sealedHearts.insert(pending[index].id)}
        }
        try? vault.save("outbox",pending)
        sealedHearts.formUnion(vault.value("heart-sealed",as:[String].self) ?? [])
        idMap=vault.value("id-map",as:[String:String].self) ?? [:]
        loadNotificationMarkers();restore();loadBookmarks()
        monitor.pathUpdateHandler={ [weak self] path in
            Task { @MainActor in
                guard let self else{return};self.online=path.status == .satisfied
                if self.online && self.unlocked {await self.refresh()}else{self.status()}
            }
        };monitor.start(queue:DispatchQueue(label:"app.asechka.connection"))
    }
    func choose(_ value:String) {
        if !isFixture, actor != value { WidgetBridge.clear() }
        actor=value
        if !isFixture { UserDefaults.standard.set(value,forKey:"person") }
        togetherEtag="";loadNotificationMarkers();loadBookmarks();restore()
    }
    func loadBookmarks(){bookmarks=Set(vault.value("bookmarks:"+actor,as:[String].self) ?? [])}
    func bookmark(_ post:Post){if !bookmarks.insert(post.key).inserted{bookmarks.remove(post.key)};do{try vault.save("bookmarks:"+actor,Array(bookmarks))}catch{self.error=error.localizedDescription}}
    var visibleQueuedCount: Int { pending.count }
    func canRetry(_ change: PendingChange) -> Bool {
        change.id != inFlightChange && (change.error != nil || (online && !cookie.isEmpty && !syncing))
    }
    func deliveryLabel(_ change: PendingChange) -> String {
        if change.error != nil { return "Couldn’t send" }
        if inFlightChange == change.id { return "Sending" }
        if !online || cookie.isEmpty || Date() < retryAfter { return "Waiting for connection" }
        return pending.first?.error == nil ? "Sending" : "Waiting for review"
    }
    func status(){
        let next: String
        if pending.contains(where: { $0.error != nil }) {
            next = "Couldn’t send · Review"
        } else if let first = pending.first {
            next = deliveryLabel(first) + " · \(pending.count)"
        } else if !online {
            next = "Offline · Saved on this phone"
        } else if cookie.isEmpty {
            next = "Reconnect with our code to sync"
        } else {
            next = (liveConnected ? "Live · " : "") + (lastSyncedAt == nil ? lastSyncedLabel : "Saved")
        }
        if message != next { message = next }
    }
    func request(_ path:String,body:Data?=nil,form:Bool=false)async throws->Data {
        guard !isFixture else { throw URLError(.notConnectedToInternet) }
        guard path.hasPrefix("/"),!path.hasPrefix("//"),!path.contains("\\"),let url=URL(string:Self.site+path)else{throw URLError(.badURL)}
        var request=URLRequest(url:url);request.httpMethod=body==nil ? "GET":"POST";request.httpBody=body
        request.setValue("application/json",forHTTPHeaderField:"Accept");request.setValue(Self.site,forHTTPHeaderField:"Origin")
        request.setValue("no-store",forHTTPHeaderField:"Cache-Control");request.setValue("Asechka-iOS/"+(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "3.2.2"),forHTTPHeaderField:"User-Agent")
        if !cookie.isEmpty {request.setValue(cookie,forHTTPHeaderField:"Cookie")}
        if body != nil {request.setValue(form ? "application/x-www-form-urlencoded":"application/json",forHTTPHeaderField:"Content-Type")}
        for (endpoint,header) in [("/api/location","X-Asechka-Location"),("/api/camera","X-Asechka-Camera"),("/api/journal","X-Asechka-Journal"),("/api/keepsakes","X-Asechka-Keepsakes"),("/api/memories","X-Asechka-Memories"),("/api/music","X-Asechka-Music"),("/api/together","X-Asechka-Together"),("/api/translation","X-Asechka-Translation"),("/api/games-session","X-Asechka-Games")] {
            if path==endpoint || path.hasPrefix(endpoint+"?") {request.setValue("1",forHTTPHeaderField:header)}
        }
        let (data,response)=try await session.data(for:request)
        guard let http=response as? HTTPURLResponse else{throw URLError(.badServerResponse)}
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode==401 {WidgetBridge.clear();cookie="";togetherEtag="";vault.remove("session");status()}
            let json=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any]
            throw ServerError(message:json?["error"] as? String ?? "Our connection needs a little moment. Your saved content is here.",status:http.statusCode)
        }
        if path=="/api/together" || path.hasPrefix("/api/together?") {
            if body != nil {togetherEtag=""}
            else if let tag=http.value(forHTTPHeaderField:"ETag"),!tag.isEmpty{togetherEtag=tag}
        }
        if path=="/api/session" {
            let headers=http.allHeaderFields.reduce(into:[String:String]()){ if let key=$1.key as? String,let value=$1.value as? String {$0[key]=value} }
            if let value=HTTPCookie.cookies(withResponseHeaderFields:headers,for:url).first(where:{$0.name=="asechka_session"}) {
                cookie=value.name+"="+value.value;try vault.save("session",cookie)
            }
        }
        return data
    }
    private func requestConditional(_ path:String,etag:String)async throws->(Data?,String?) {
        guard !isFixture else { throw URLError(.notConnectedToInternet) }
        guard path.hasPrefix("/"),!path.hasPrefix("//"),!path.contains("\\"),let url=URL(string:Self.site+path)else{throw URLError(.badURL)}
        var req=URLRequest(url:url);req.httpMethod="GET"
        req.setValue("application/json",forHTTPHeaderField:"Accept");req.setValue(Self.site,forHTTPHeaderField:"Origin")
        req.setValue("no-store",forHTTPHeaderField:"Cache-Control");req.setValue("Asechka-iOS/"+(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "3.2.2"),forHTTPHeaderField:"User-Agent")
        if !etag.isEmpty {req.setValue(etag,forHTTPHeaderField:"If-None-Match")}
        if !cookie.isEmpty {req.setValue(cookie,forHTTPHeaderField:"Cookie")}
        if path=="/api/together" || path.hasPrefix("/api/together?") {req.setValue("1",forHTTPHeaderField:"X-Asechka-Together")}
        let (data,response)=try await session.data(for:req)
        guard let http=response as? HTTPURLResponse else{throw URLError(.badServerResponse)}
        if http.statusCode==304 {return (nil,http.value(forHTTPHeaderField:"ETag") ?? etag)}
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode==401 {WidgetBridge.clear();cookie="";togetherEtag="";vault.remove("session");status()}
            let json=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any]
            throw ServerError(message:json?["error"] as? String ?? "Our connection needs a little moment. Your saved content is here.",status:http.statusCode)
        }
        return (data,http.value(forHTTPHeaderField:"ETag"))
    }
    func browserCookie()->HTTPCookie?{guard !cookie.isEmpty,let value=cookie.split(separator:"=",maxSplits:1).last else{return nil};return HTTPCookie(properties:[.domain:"asechka-website.youssef-elboraei-2010.workers.dev",.path:"/",.name:"asechka_session",.value:String(value),.secure:"TRUE",.expires:Date().addingTimeInterval(3600)])}
    func requireCode(background:Bool=false){
        guard biometricEnabled else{if background{accessEpoch += 1};requiresCode=false;return}
        if biometricPrompt && !background{return}
        if background{BiometricAccess.cancel();biometricPrompt=false}
        flushHeartTaps();accessEpoch += 1;requiresCode=true;busy=false;doorError=nil
    }
    func setBiometrics(_ enabled:Bool)async {
        if !enabled{BiometricAccess.remove();biometricEnabled=false;requiresCode=false;try? vault.save("biometric-enabled",false);return}
        guard unlocked,!requiresCode,BiometricAccess.available else{return}
        let visit=accessEpoch;biometricPrompt=true
        defer{if visit==accessEpoch{biometricPrompt=false}}
        do{try await BiometricAccess.authenticate(enroll:true);guard visit==accessEpoch else{return};try vault.save("biometric-enabled",true);biometricEnabled=true}
        catch{if visit==accessEpoch{self.error="Biometrics weren’t enabled. Our code still works."}}
    }
    func biometricLogin()async {
        guard !busy,biometricEnabled,requiresCode,vault.read("snapshot:/api/memories") != nil else{return}
        let visit=accessEpoch;biometricPrompt=true;busy=true;doorError=nil
        defer{if visit==accessEpoch{biometricPrompt=false;busy=false}}
        do{
            try await BiometricAccess.authenticate(enroll:false)
            guard visit==accessEpoch else{return}
            locked=false;try vault.save("locked",false);unlocked=true;requiresCode=false;restore();status();Touch.tap(true);await refresh()
        }catch{if visit==accessEpoch{doorError="Try \(BiometricAccess.name) or your phone’s passcode again."}}
    }
    func login(_ code:String)async {
        guard !busy else{return}
        guard !code.isEmpty else{doorError="Enter our little code first.";return}
        let visit=accessEpoch
        busy=true;doorError=nil
        defer{if visit==accessEpoch{busy=false}}
        func accept()async {
            guard visit==accessEpoch else{return}
            locked=false;try? vault.save("locked",false);unlocked=true;requiresCode=false;restore();status();Touch.tap(true)
            await refresh()
        }
        func savedCodeMatches()->Bool {
            guard let check=vault.value("offline-code",as:[String].self),check.count==2,vault.read("snapshot:/api/memories") != nil else{return false}
            return Self.verifier(code,check[0])==check[1]
        }
        if !online {
            if savedCodeMatches(){await accept()}
            else{doorError="Use the code last used on this phone, or connect to open it for the first time."}
            return
        }
        do {
            var components=URLComponents();components.queryItems=[URLQueryItem(name:"password",value:code)]
            _=try await request("/api/session",body:Data((components.percentEncodedQuery ?? "").replacingOccurrences(of:"+",with:"%2B").utf8),form:true)
            guard visit==accessEpoch else{return}
            let salt=UUID().uuidString
            try vault.save("offline-code",[salt,Self.verifier(code,salt)])
            await accept()
        }catch {
            guard visit==accessEpoch else{return}
            if (error as? ServerError)?.status != 401,savedCodeMatches(){await accept()}
            else{let message=(error as? ServerError)?.status == 401 ? "That code needs another little try. ♡":error.localizedDescription;doorError=message;if unlocked{self.error=message}}
        }
    }
    static func verifier(_ code:String,_ salt:String)->String {
        SHA256.hash(data:Data((salt+":"+code).utf8)).map{String(format:"%02x",$0)}.joined()
    }
    func lock(){WidgetBridge.clear();requireCode();locked=true;unlocked=false;togetherEtag="";try? vault.save("locked",true);cookie="";vault.remove("session")}
    private func scheduleWidgetSave(immediate:Bool=false) {
        guard !isFixture else { return }
        widgetSaveTask?.cancel(); widgetSaveTask=nil
        if immediate {
            WidgetBridge.save(self)
            return
        }
        widgetSaveTask=Task { [weak self] in
            do { try await Task.sleep(nanoseconds:1_500_000_000) } catch { return }
            guard let self,!Task.isCancelled else { return }
            WidgetBridge.save(self)
        }
    }
    func restoreTogether(scheduleWidgets:Bool=true) {
        var nextMessages:[LittleMessage]=[]; var nextPinned:LittleMessage?=nil; var nextPrompt:DailyPromptState?=nil
        var nextDateIdeas:[DateIdea]=[]; var nextDateSpin:DateSpin?=nil; var nextVoiceNotes:[VoiceNote]=[]; var nextRecap:MonthlyRecap?=nil
        var nextVibes:[String:HeartVibeInfo]=[:]; var nextStatus:[String:StatusNoteInfo]=[:]; var nextNudges:[String:NudgeInfo]=[:]
        var nextHeartDays:[String:[String:Int]]=[:]; var nextReceipts:Set<String>=[]; var nextPolicy:[String:Any]=[:]
        var nextServerDay=""; var nextServerAsOf:Date?=nil; var nextHearts:[String:String]=[:]
        let nextWishes=(vault.read("snapshot:/api/together").flatMap{try? JSONDecoder().decode(WishList.self,from:$0)})?.bucketList ?? []
        if let data=vault.read("snapshot:/api/together"),let json=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] {
            if let raw=json["messages"],let encoded=try? JSONSerialization.data(withJSONObject:raw){nextMessages=(try? JSONDecoder().decode([LittleMessage].self,from:encoded)) ?? []}
            if let rawPinned=json["pinnedNote"],!(rawPinned is NSNull),let encoded=try? JSONSerialization.data(withJSONObject:rawPinned){nextPinned=try? JSONDecoder().decode(LittleMessage.self,from:encoded)}
            if let rawPrompt=json["dailyPrompt"],!(rawPrompt is NSNull),let encoded=try? JSONSerialization.data(withJSONObject:rawPrompt){nextPrompt=try? JSONDecoder().decode(DailyPromptState.self,from:encoded)}
            if let rawDates=json["dateIdeas"],!(rawDates is NSNull),let encoded=try? JSONSerialization.data(withJSONObject:rawDates){nextDateIdeas=(try? JSONDecoder().decode([DateIdea].self,from:encoded)) ?? []}
            if let rawSpin=json["dateSpin"],!(rawSpin is NSNull),let encoded=try? JSONSerialization.data(withJSONObject:rawSpin){nextDateSpin=try? JSONDecoder().decode(DateSpin.self,from:encoded)}
            if let rawVoices=json["voiceNotes"],!(rawVoices is NSNull),let encoded=try? JSONSerialization.data(withJSONObject:rawVoices){nextVoiceNotes=(try? JSONDecoder().decode([VoiceNote].self,from:encoded)) ?? []}
            if let rawRecap=json["monthlyRecap"],!(rawRecap is NSNull),let encoded=try? JSONSerialization.data(withJSONObject:rawRecap){nextRecap=try? JSONDecoder().decode(MonthlyRecap.self,from:encoded)}
            if let rawVibes=json["heartVibes"] as? [String:Any] {
                for (k,v) in rawVibes {
                    if !(v is NSNull),let encoded=try? JSONSerialization.data(withJSONObject:v),let info=try? JSONDecoder().decode(HeartVibeInfo.self,from:encoded){nextVibes[k]=info}
                }
            }
            if let rawStatus=json["statusNotes"] as? [String:Any] {
                for (k,v) in rawStatus {
                    if !(v is NSNull),let encoded=try? JSONSerialization.data(withJSONObject:v),let info=try? JSONDecoder().decode(StatusNoteInfo.self,from:encoded){nextStatus[k]=info}
                }
            }
            if let rawNudges=json["nudges"] as? [String:Any] {
                for (k,v) in rawNudges {
                    if !(v is NSNull),let encoded=try? JSONSerialization.data(withJSONObject:v),let info=try? JSONDecoder().decode(NudgeInfo.self,from:encoded){nextNudges[k]=info}
                }
            }
            let values=json["hearts"] as? [String:Any] ?? [:]
            nextPolicy=json["heartStreak"] as? [String:Any] ?? [:]
            nextServerDay=(json["streakStatus"] as? [String:Any])?["today"] as? String ?? ""
            nextServerAsOf=BookDates.instant((json["streakStatus"] as? [String:Any])?["asOf"] as? String ?? "")
            nextHearts=values.compactMapValues{($0 as? [String:Any])?["sentAt"] as? String}
            nextHeartDays=json["heartDays"] as? [String:[String:Int]] ?? [:]
            nextReceipts=Set(json["heartReceipts"] as? [String] ?? [])
        }
        if littleMessages != nextMessages { littleMessages=nextMessages }
        if pinnedNote != nextPinned { pinnedNote=nextPinned }
        nextPrompt?.protectAnswers(for:actor)
        if dailyPrompt != nextPrompt { dailyPrompt=nextPrompt }
        if dateIdeas != nextDateIdeas { dateIdeas=nextDateIdeas }
        if dateSpin != nextDateSpin { dateSpin=nextDateSpin }
        if voiceNotes != nextVoiceNotes { voiceNotes=nextVoiceNotes }
        if monthlyRecap != nextRecap { monthlyRecap=nextRecap }
        if heartVibes != nextVibes { heartVibes=nextVibes }
        if statusNotes != nextStatus { statusNotes=nextStatus }
        if nudges != nextNudges { nudges=nextNudges }
        heartStreakPolicy=nextPolicy; serverHeartDay=nextServerDay; serverHeartAsOf=nextServerAsOf
        heartReceipts=nextReceipts
        if wishes != nextWishes { wishes=nextWishes }
        if hearts != nextHearts { hearts=nextHearts }
        if heartDays != nextHeartDays { heartDays=nextHeartDays }
        for change in pending where change.path=="/api/together" {
            if change.error != nil { continue }
            projectOther(change)
        }
        if pinnedNote == nil {
            let fallback = littleMessages.last(where: { $0.isJar && $0.pinned == true && ($0.text != nil || !$0.preview.isEmpty) }) ?? littleMessages.last(where: { $0.isJar && $0.text != nil })
            if pinnedNote != fallback { pinnedNote = fallback }
        }
        if scheduleWidgets { scheduleWidgetSave(immediate:false) }
    }
    func restore(){
        let seen = Set(vault.value("home-seen:" + actor,as:[String].self) ?? [])
        if seen != acknowledgedEvents { acknowledgedEvents = seen }
        restoreTogether(scheduleWidgets:false)
        memories=vault.value("snapshot:/api/memories",as:Memories.self) ?? bundledMemories()
        if let musicData=vault.read("snapshot:/api/music"),let decoded=try? JSONDecoder().decode(SongList.self,from:musicData) {
            songs=decoded.tracks; momentSong=decoded.moment
        } else { songs=[]; momentSong=nil }
        if let data=vault.read("snapshot:/api/daily-memory"),let json=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] {
            let memory=json["memory"] as? [String:Any]
            dailyText=memory?["text"] as? String ?? memory?["caption"] as? String ?? memory?["title"] as? String ?? "A new little moment, every day."
            if let tb=json["throwback"] as? [String:Any] {
                throwbackLabel=tb["throwbackLabel"] as? String ?? tb["label"] as? String ?? "On this day"
                let nested=tb["memory"] as? [String:Any]
                throwbackText=tb["text"] as? String ?? tb["caption"] as? String ?? nested?["text"] as? String ?? nested?["caption"] as? String ?? ""
            } else { throwbackLabel=""; throwbackText="" }
        }
        if let camData=vault.read("snapshot:/api/camera"),let camJson=(try? JSONSerialization.jsonObject(with:camData)) as? [String:Any],let rolls=camJson["rolls"] as? [[String:Any]] {
            if let active=rolls.last(where:{($0["developedAt"] as? String)?.isEmpty ?? true}) {
                let cap=active["capacity"] as? Int ?? 8
                let shots=active["shots"] as? [[String:Any]] ?? []
                let ready=(active["sundayReady"] as? Bool ?? false) || shots.count>=cap
                let lastBy=active["lastShotActor"] as? String ?? ""
                let partnerShot = !lastBy.isEmpty && lastBy != actor
                if ready { cameraBadge="Roll ready to develop! ✨" }
                else if !shots.isEmpty { cameraBadge="\(shots.count)/\(cap) shots" + (partnerShot ? " · \(partner) shot ✨" : " · Sun 8pm ET") }
                else { cameraBadge="\(cap) weekly shots · Sun 8pm ET" }
            } else { cameraBadge="Start a new 8-shot roll · Sun 8pm ET" }
        }
        if let vaultData=vault.read("snapshot:/api/vault"),let vaultJson=(try? JSONSerialization.jsonObject(with:vaultData)) as? [String:Any],let vaults=vaultJson["vaults"] as? [[String:Any]] {
            let readyCount=vaults.filter{($0["ready"] as? Bool)==true}.count
            let locked=vaults.filter{($0["ready"] as? Bool) != true}
            if readyCount > 0 {
                vaultBadge="\(readyCount) ready to open ✨"
            } else if !locked.isEmpty {
                let now=Date()
                let soonest=locked.compactMap{BookDates.instant($0["opensAt"] as? String ?? "")}.sorted().first
                if let nextDate=soonest {
                    let days=max(0,Int(ceil(nextDate.timeIntervalSince(now)/86400)))
                    if days <= 1 { vaultBadge="\(locked.count) locked · Opens soon" }
                    else if days <= 14 { vaultBadge="\(locked.count) locked · In \(days)d" }
                    else {
                        let f=DateFormatter();f.locale=Locale(identifier:"en_US");f.timeZone=BookDates.eastern;f.dateFormat="MMM d"
                        vaultBadge="\(locked.count) locked · Opens \(f.string(from:nextDate))"
                    }
                } else { vaultBadge="\(locked.count) \(locked.count==1 ? "capsule":"capsules") sealed" }
            } else { vaultBadge="Seal notes for later · Shared vault" }
        }
        journal=restoreBook("/api/journal","journal");keepsakes=restoreBook("/api/keepsakes","keepsakes")
        translations=vault.value("translations:"+actor,as:[Translation].self) ?? []
        for change in pending where change.error == nil && change.path != "/api/together" {
            Projection.apply(change,to:&memories);projectOther(change)
        }
        scheduleWidgetSave(immediate:true)
    }
    private func bundledMemories()->Memories {
        guard !isFixture else { return Memories() }
        guard let url=Bundle.main.url(forResource:"memories",withExtension:"json",subdirectory:"default"),let data=try? Data(contentsOf:url)else{return Memories()}
        return (try? JSONDecoder().decode(Memories.self,from:data)) ?? Memories()
    }
    func refresh()async {
        guard !refreshing,unlocked,!locked,!requiresCode,online,!cookie.isEmpty else{status();return}
        refreshing=true;defer{refreshing=false;status()}
        await sync()
        var succeeded=false
        let togetherPath=actor.isEmpty ? "/api/together":"/api/together?actor="+actor
        let endpoints=[("/api/memories","/api/memories"),("/api/music","/api/music"),("/api/together",togetherPath),("/api/daily-memory","/api/daily-memory"),("/api/keepsakes","/api/keepsakes"),("/api/journal","/api/journal"),("/api/camera","/api/camera"),("/api/vault","/api/vault")]
        let results=await withTaskGroup(of:(String,Data?,Error?).self){group in
            for (key,path) in endpoints {
                group.addTask{
                    do { return (key,try await self.request(path),nil) }
                    catch { return (key,nil,error) }
                }
            }
            var out:[(String,Data?,Error?)]=[]
            for await item in group { out.append(item) }
            return out
        }
        for (key,data,err) in results {
            guard !locked else{return}
            if let data {
                succeeded=true
                do {
                    if key=="/api/together"{try saveTogether(data)}else{try vault.write("snapshot:"+key,data)}
                } catch { if key != "/api/vault",vault.read("snapshot:"+key)==nil {self.error=error.localizedDescription} }
            } else if let err, key != "/api/vault", vault.read("snapshot:"+key)==nil {
                self.error=err.localizedDescription
            }
        }
        guard !locked else{return}
        if succeeded {
            let now=Date(); lastSyncedAt=now
            UserDefaults.standard.set(now.timeIntervalSince1970,forKey:"last-synced-at")
        }
        restore();checkForPartnerNotifications()
        Task { await self.prefetch() }
        Task { _ = await self.checkForUpdate(manual: false) }
        if alertsEnabled { Task { await self.registerNativePushDevice() } }
    }
    func checkForUpdate(manual:Bool=false)async -> String? {
        guard unlocked,!locked,online,!cookie.isEmpty else { return manual ? "Connect to check for updates." : nil }
        if !manual && Date().timeIntervalSince(lastUpdateCheck) < 6 * 3600 { return nil }
        lastUpdateCheck = Date()
        do {
            let data = try await request("/updates/android.json")
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String:Any],
                  let remoteCode = json["versionCode"] as? Int,
                  let remoteName = json["versionName"] as? String else {
                return manual ? "Couldn’t read update details right now." : nil
            }
            let localCode = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0
            if remoteCode > localCode {
                availableUpdateVersion = remoteName
                availableUpdateNotes = json["notes"] as? String
                return "Asechka \(remoteName) is available."
            } else {
                availableUpdateVersion = nil
                availableUpdateNotes = nil
                return manual ? "You’re on the latest version." : nil
            }
        } catch {
            return manual ? "Couldn’t check for updates right now." : nil
        }
    }
    func refreshVaultBadge()async {
        guard unlocked,!locked,online else{return}
        if let data=try? await request("/api/vault") { try? vault.write("snapshot:/api/vault",data); restore() }
    }
    func sendHeart(vibe:String?=nil,count:Int=1)throws {
        let from=actor=="asnat" ? "asechka":"me"
        let add=max(1,min(1000,count))
        lastHeartTapAt=Date()
        if let vibe,!vibe.isEmpty {
            flushHeartTaps()
            let day=HeartLedger.day()
            try enqueue("/api/together",["action":"sendHeart","from":from,"day":day,"count":add,"vibe":vibe])
            return
        }
        let key=from+"|"+HeartLedger.day()
        heartTaps[key,default:0]+=add
        heartCounter.add(key:key,count:add)
        heartCommit?.cancel()
        heartCommit=Task{do{try await Task.sleep(nanoseconds:300_000_000)}catch{return};guard !Task.isCancelled else{return};flushHeartTaps()}
    }
    private static let isoFormatter = ISO8601DateFormatter()
    private func flushHeartTaps(){
        heartCommit?.cancel();heartCommit=nil
        guard !heartTaps.isEmpty else{heartCounter.reset();return}
        lastHeartTapAt=Date()
        let taps=heartTaps;heartTaps=[:]
        heartCounter.reset()
        var next=pending,days=heartDays,newHearts=hearts
        let stamp=Self.isoFormatter.string(from:Date())
        do {
            for (key,count) in taps {
                let parts=key.split(separator:"|").map(String.init),from=parts[0],day=parts[1]
                var merged=false
                for index in next.indices.reversed() where next[index].path=="/api/together" && next[index].error==nil && next[index].id != inFlightChange && !sealedHearts.contains(next[index].id) {
                    guard var body=(try? JSONSerialization.jsonObject(with:next[index].body)) as? [String:Any],body["action"] as? String=="sendHeart",body["from"] as? String==from,body["day"] as? String==day,body["vibe"]==nil,(body["count"] as? Int ?? 1)+count<=1000000 else{continue}
                    body["count"]=(body["count"] as? Int ?? 1)+count;next[index].body=try JSONSerialization.data(withJSONObject:body,options:[.sortedKeys]);merged=true;break
                }
                if !merged {
                    let body:[String:Any]=["action":"sendHeart","from":from,"day":day,"count":count,"operationId":UUID().uuidString.lowercased()]
                    next.append(PendingChange(id:UUID().uuidString,path:"/api/together",body:try JSONSerialization.data(withJSONObject:body,options:[.sortedKeys]),createdAt:stamp))
                }
                days[day,default:[:]][from,default:0]+=count;newHearts[from]=stamp
            }
            pending=next
            if heartDays != days { heartDays=days }
            if hearts != newHearts { hearts=newHearts }
            vault.saveDeferred("outbox",next){[weak self] error in
                guard let error else{return}
                Task{@MainActor in self?.error="Your phone couldn’t finish saving those hearts. Please keep the app open and try again. "+error.localizedDescription}
            }
            status()
            heartFlush?.cancel()
            heartFlush=Task{do{try await Task.sleep(nanoseconds:380_000_000)}catch{return};guard !Task.isCancelled else{return};heartFlush=nil;await sync();if heartTaps.isEmpty && heartCommit==nil {restoreTogether(scheduleWidgets:true);status()}}
        }catch{heartTaps.merge(taps,uniquingKeysWith:+);for (k,c) in taps{heartCounter.add(key:k,count:c)};self.error=error.localizedDescription}
    }
    func finishHeartSaves()async {flushHeartTaps();await vault.drain()}

    func forceRefresh()async {
        retryAfter = .distantPast
        await finishHeartSaves()
        var next=pending,recovered=false
        for index in next.indices where next[index].error != nil {
            guard let body=(try? JSONSerialization.jsonObject(with:next[index].body)) as? [String:Any],next[index].path=="/api/together",body["action"] as? String=="sendHeart" else{continue}
            next[index].error=nil;recovered=true
        }
        if recovered {do{try vault.save("outbox",next);pending=next}catch{self.error=error.localizedDescription}}
        await refresh()
    }

    func enqueue(_ path:String,_ input:[String:Any])throws {
        var body=input
        if body["operationId"]==nil {body["operationId"]=UUID().uuidString.lowercased()}
        let data=try JSONSerialization.data(withJSONObject:body,options:[.sortedKeys])
        if let encoded=body["photo"] as? String,let bytes=Data(base64Encoded:String(encoded.dropFirst(23))) {
            let key=path=="/api/journal" ? "/api/journal?photo=\(body["operationId"] as? String ?? "")" : path=="/api/memories" ? "/"+Projection.photoPath(body) : "/api/together-photo?kind=bucket&id=\(body["operationId"] as? String ?? "")"
            try vault.write("image:"+key,bytes)
        }
        let change=PendingChange(id:UUID().uuidString,path:path,body:data,createdAt:ISO8601DateFormatter().string(from:Date()))
        var next=pending;next.append(change);try vault.save("outbox",next);pending=next;restore();status()
        Task{await sync();restore();status()}
    }
    func sync()async {
        guard !syncing,online,!cookie.isEmpty,!locked,!requiresCode,Date()>=retryAfter else{return};flushHeartTaps();syncing=true;defer{syncing=false;inFlightChange=nil;status()}
        var batches=0
        while !locked && !requiresCode && online && !cookie.isEmpty {
            if !heartTaps.isEmpty { flushHeartTaps() }
            guard let first=pending.first?.error==nil ? pending.first:pending.first(where:{change in
                guard change.error==nil,change.path=="/api/together",let body=(try? JSONSerialization.jsonObject(with:change.body)) as? [String:Any] else{return false}
                return ["sendHeart","sendMessage","closeMessage","pinMessage","answerPrompt","addCustomPrompt","removeCustomPrompt","setStatusNote","sendNudge","saveDateIdea","removeDateIdea","pickDateIdea","sendVoiceNote","markVoiceNoteListened","removeVoiceNote"].contains(body["action"] as? String ?? "")
            }) else{break}
            let isHeart=((try? JSONSerialization.jsonObject(with:first.body)) as? [String:Any])?["action"] as? String=="sendHeart"
            if isHeart{batches += 1;if batches>12{break}}
            inFlightChange=first.id
            do {
                var body=(try JSONSerialization.jsonObject(with:first.body)) as? [String:Any] ?? [:]
                if body["action"] as? String=="sendHeart" {sealedHearts.insert(first.id);try vault.save("heart-sealed",Array(sealedHearts))}
                for field in ["expectedVersion","expectedId","expectedRevision"] {
                    if var value=body[field] as? String {for _ in 0..<50 {guard let next=idMap[value] else{break};value=next};body[field]=value}
                }
                let reqPath=first.path=="/api/together" && !actor.isEmpty ? "/api/together?actor="+actor : first.path
                let data=try await request(reqPath,body:JSONSerialization.data(withJSONObject:body))
                guard !locked else{return}
                if first.path=="/api/memories",let saved=try? JSONDecoder().decode(Memories.self,from:data),let op=body["operationId"] as? String {
                    let id=body["id"] as? String ?? op
                    if let post=saved.posts.first(where:{$0.id==id}),let version=post.editVersion {idMap["local:"+op]=version}
                }
                if let json=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] {
                    if first.path=="/api/together",let list=json["bucketList"] as? [[String:Any]],let op=body["operationId"] as? String,
                       let value=list.first(where:{$0["id"] as? String==body["id"] as? String})?["revision"] as? String {idMap[op]=value}
                    if first.path=="/api/music",let list=json["tracks"] as? [[String:Any]],let value=list.first(where:{$0["rank"] as? Int==body["rank"] as? Int})?["id"] as? String {idMap[first.id]=value}
                }
                if first.path=="/api/together"{try saveTogether(data)}else{try vault.write("snapshot:"+first.path,data)};try vault.save("id-map",idMap)
                var next=pending;next.removeAll{$0.id==first.id};try vault.save("outbox",next);pending=next
                sealedHearts.remove(first.id);try? vault.save("heart-sealed",Array(sealedHearts))
            }catch {
                retryAfter=Date().addingTimeInterval(1.5)
                if isHeart,(error as? ServerError)?.status==409 {
                    if await reconcileHeart(first){continue}
                    break
                }
                if let server=error as? ServerError,server.status==429,let body=(try? JSONSerialization.jsonObject(with:first.body)) as? [String:Any],body["action"] as? String=="sendMessage",let index=pending.firstIndex(where:{$0.id==first.id}){pending[index].error=server.message;try? vault.save("outbox",pending);continue}
                if let server=error as? ServerError,(400..<500).contains(server.status),![401,429].contains(server.status),let index=pending.firstIndex(where:{$0.id==first.id}) {
                    pending[index].error=server.message;try? vault.save("outbox",pending)
                };break
            }
        }
    }
    private func reconcileHeart(_ change:PendingChange)async->Bool {
        do {
            guard let body=(try JSONSerialization.jsonObject(with:change.body)) as? [String:Any],let op=body["operationId"] as? String else{return false}
            let data=try await request("/api/together?heartOperation="+op)
            guard let response=(try JSONSerialization.jsonObject(with:data)) as? [String:Any],let receipt=response["heartReceipt"] as? [String:Any],receipt["operationId"] as? String==op,receipt["from"] as? String==body["from"] as? String,
                  body["day"]==nil || body["day"] as? String==receipt["day"] as? String,let accepted=receipt["count"] as? Int,accepted>0 else{return false}
            let rest=max(0,(body["count"] as? Int ?? 1)-accepted)
            var next=pending
            guard let index=next.firstIndex(where:{$0.id==change.id}) else{return true}
            if rest>0 {
                var replacement=body;replacement["count"]=rest;replacement["operationId"]=UUID().uuidString.lowercased()
                next[index]=PendingChange(id:UUID().uuidString,path:change.path,body:try JSONSerialization.data(withJSONObject:replacement,options:[.sortedKeys]),createdAt:change.createdAt)
            }else{next.remove(at:index)}
            try saveTogether(data);try vault.save("outbox",next);pending=next
            sealedHearts.remove(change.id);try? vault.save("heart-sealed",Array(sealedHearts));restore();status();return true
        }catch{return false}
    }
    func retry(_ change:PendingChange) {
        guard change.id != inFlightChange,let index=pending.firstIndex(where:{$0.id==change.id}) else{return}
        var next=pending; next[index].error=nil
        do {
            try vault.save("outbox",next); pending=next; retryAfter = .distantPast; restore(); status()
            Task { await sync(); restore(); status() }
        } catch { self.error=error.localizedDescription }
    }
    func discard(_ change:PendingChange){guard change.error != nil,change.id != inFlightChange,pending.contains(change) else{return};do{var next=pending;next.removeAll{$0.id==change.id};try vault.save("outbox",next);pending=next;restore();status()}catch{self.error=error.localizedDescription}}
    private func projectOther(_ change:PendingChange){
        guard let b=(try? JSONSerialization.jsonObject(with:change.body)) as? [String:Any] else{return}
        if change.path=="/api/together" {
            let action=b["action"] as? String ?? ""
            if action=="sendMessage",let id=b["operationId"] as? String,!littleMessages.contains(where:{$0.id==id}) {
                let text=b["text"] as? String ?? "",from=b["actor"] as? String ?? actor
                let mode=b["mode"] as? String ?? "once",pinned=mode=="jar" && (b["pinned"] as? Bool ?? false)
                if pinned { for i in littleMessages.indices { littleMessages[i].pinned = false } }
                let note=LittleMessage(id:id,from:from,to:from=="asnat" ? "youssef":"asnat",text:text,preview:String(text.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ").prefix(60))+(text.count>60 ? "…":""),day:HeartLedger.day(BookDates.instant(change.createdAt) ?? Date()),createdAt:change.createdAt,mode:mode,pinned:pinned,pending:true)
                littleMessages.append(note)
                if pinned { pinnedNote = note }
                return
            }
            if action=="closeMessage"{if let index=littleMessages.firstIndex(where:{$0.id==b["id"] as? String}){if !littleMessages[index].isJar { littleMessages[index].text=nil }; littleMessages[index].closedAt=change.createdAt};return}
            if action=="pinMessage"{let id=b["id"] as? String ?? "",pinned=b["pinned"] as? Bool ?? true; for i in littleMessages.indices { if littleMessages[i].id == id { littleMessages[i].pinned = pinned } else if pinned { littleMessages[i].pinned = false } }; pinnedNote = littleMessages.last(where: { $0.isJar && $0.pinned == true }); return}
            if ["answerPrompt", "addCustomPrompt", "removeCustomPrompt"].contains(action) {
                dailyPrompt?.project(b, createdAt: change.createdAt, viewer: actor)
                return
            }
            if action=="setStatusNote" {
                let from=b["from"] as? String ?? (actor=="asnat" ? "asechka":"me")
                let text=(b["text"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
                if text.isEmpty { statusNotes.removeValue(forKey:from) }
                else { statusNotes[from]=StatusNoteInfo(text:text,sentAt:change.createdAt) }
                return
            }
            if action=="sendNudge" {
                let from=b["from"] as? String ?? (actor=="asnat" ? "asechka":"me")
                let text=(b["text"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
                nudges[from]=NudgeInfo(id:b["operationId"] as? String ?? change.id,from:from,to:from=="me" ? "asechka":"me",text:text.isEmpty ? "Thinking of you right now 💫":text,sentAt:change.createdAt)
                return
            }
            if action=="saveDateIdea" {
                let id=b["id"] as? String ?? (b["operationId"] as? String ?? change.id)
                let done=b["done"] as? Bool ?? false
                let rawR=b["ratings"] as? [String:Int]
                if let idx=dateIdeas.firstIndex(where:{$0.id==id}) {
                    dateIdeas[idx].title=b["title"] as? String ?? dateIdeas[idx].title
                    dateIdeas[idx].category=b["category"] as? String ?? dateIdeas[idx].category
                    dateIdeas[idx].note=b["note"] as? String ?? dateIdeas[idx].note
                    dateIdeas[idx].done=done
                    if let rawR {
                        var cur=dateIdeas[idx].ratings ?? DateIdeaRatings()
                        if let a=rawR["asnat"] { cur.asnat=a }
                        if let y=rawR["youssef"] { cur.youssef=y }
                        dateIdeas[idx].ratings=done ? cur : DateIdeaRatings()
                    } else if !done { dateIdeas[idx].ratings=DateIdeaRatings() }
                } else {
                    dateIdeas.append(DateIdea(id:id,title:b["title"] as? String ?? "",category:b["category"] as? String ?? "date",note:b["note"] as? String,addedBy:b["actor"] as? String ?? actor,done:done,doneAt:done ? change.createdAt : nil,ratings:DateIdeaRatings(),createdAt:change.createdAt,updatedAt:change.createdAt,revision:b["operationId"] as? String))
                }
                return
            }
            if action=="removeDateIdea" {
                let id=b["id"] as? String ?? ""
                dateIdeas.removeAll{$0.id==id}
                if dateSpin?.ideaId==id { dateSpin=nil }
                return
            }
            if action=="pickDateIdea" || action=="sendVoiceNote" || action=="markVoiceNoteListened" || action=="removeVoiceNote" {
                if action=="removeVoiceNote", let id=b["id"] as? String { voiceNotes.removeAll{$0.id==id} }
                if action=="markVoiceNoteListened", let id=b["id"] as? String, let idx=voiceNotes.firstIndex(where:{$0.id==id}) {
                    var map=voiceNotes[idx].listenedBy ?? [:]
                    map[b["actor"] as? String ?? actor]=change.createdAt
                    voiceNotes[idx].listenedBy=map
                }
                return
            }
            if action=="sendHeart" {
                HeartLedger.apply(b,to:&heartDays,receipts:heartReceipts,createdAt:change.createdAt)
                let from=b["from"] as? String ?? "me"; hearts[from]=change.createdAt
                if let vibe=b["vibe"] as? String,!vibe.isEmpty {
                    let meta=HomeHub.vibeMeta(vibe)
                    heartVibes[from]=HeartVibeInfo(vibe:vibe,label:meta.1,symbol:meta.0,sentAt:change.createdAt)
                }
                return
            }
            guard let id=b["id"] as? String else{return}
            if action=="removeItem"{wishes.removeAll{$0.id==id};return}
            if let index=wishes.firstIndex(where:{$0.id==id}) {
                if action=="saveItem" {wishes[index].title=b["title"] as? String ?? wishes[index].title;wishes[index].place=b["place"] as? String;wishes[index].note=b["note"] as? String}
                wishes[index].completed=b["completed"] as? Bool;wishes[index].revision=b["operationId"] as? String
                if b["photo"] != nil {wishes[index].photoId=b["operationId"] as? String}
            }else if action=="saveItem" {wishes.append(Wish(id:id,title:b["title"] as? String ?? "",place:b["place"] as? String,note:b["note"] as? String,completed:b["completed"] as? Bool,revision:b["operationId"] as? String,photoId:b["photo"] != nil ? b["operationId"] as? String:nil))}
        }
        if change.path=="/api/music" {
            let action=b["action"] as? String ?? ""
            if action=="clearMoment" { momentSong = nil; return }
            if action=="setMoment",let id=b["trackId"] as? Int,var song=vault.value("song:\(id)",as:Song.self) {
                song.note=b["note"] as? String; song.actor=b["actor"] as? String; song.updatedAt=change.createdAt
                momentSong=song; return
            }
            if let rank=b["rank"] as? Int {
                songs.removeAll{$0.rank==rank}
                if action=="save",let id=b["trackId"] as? Int,var song=vault.value("song:\(id)",as:Song.self) {song.rank=rank;song.savedId=change.id;song.revision=change.id;song.note=b["note"] as? String;songs.append(song)}
                songs.sort{($0.rank ?? 0)<($1.rank ?? 0)}
            }
        }
    }
    func like(_ post:Post,_ liked:Bool){do{try enqueue("/api/memories",["action":"setLike","kind":post.kind,"id":post.id,"actor":actor,"liked":liked])}catch{self.error=error.localizedDescription}}
    func react(_ post:Post,_ emoji:String){let current=post.social?.reactions[actor] ?? "";do{try enqueue("/api/memories",["action":"setReaction","kind":post.kind,"id":post.id,"actor":actor,"reaction":current==emoji ? "":emoji])}catch{self.error=error.localizedDescription}}
    func comment(_ post:Post,_ text:String)throws{try enqueue("/api/memories",["action":"addComment","kind":post.kind,"id":post.id,"actor":actor,"text":text])}
    func current(_ post:Post)->Post{memories.posts.first{$0.id==post.id} ?? post}
    func image(_ source:String)async->Data? {
        guard !source.isEmpty else{return nil}
        var cache=source,bundled=source.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        if source.hasPrefix("/api/together-photo?kind=memory"),let parts=URLComponents(string:source),let id=parts.queryItems?.first(where:{$0.name=="id"})?.value,
           let photo=memories.photos.first(where:{$0.id==id}),let src=photo.src {cache="/"+src;bundled=src}
        if bundled.hasPrefix("assets/"),!bundled.contains(".."),let url=Bundle.main.url(forResource:String(bundled.dropFirst(7)),withExtension:nil,subdirectory:"default"),let data=try? Data(contentsOf:url){verifiedMedia.insert(source);return data}
        if let data=vault.read("image:"+cache){verifiedMedia.insert(source);return data}
        guard online,!isFixture else{return nil}
        do {
            let data:Data
            if source.hasPrefix("https://"),let url=URL(string:source),url.host?.hasSuffix(".mzstatic.com")==true {
                let (bytes,response)=try await session.data(from:url);guard (response as? HTTPURLResponse)?.statusCode==200,bytes.count<12_000_000 else{return nil};data=bytes
            }else{data=try await request(source.hasPrefix("/") ? source : "/"+source)}
            guard data.count<12_000_000 else{return nil};try vault.write("image:"+cache,data);verifiedMedia.insert(source);return data
        }catch{return nil}
    }
    private func isImageCached(_ source:String)->Bool {
        guard !source.isEmpty else{return true}
        if verifiedMedia.contains(source){return true}
        var cache=source,bundled=source.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        if source.hasPrefix("/api/together-photo?kind=memory"),let parts=URLComponents(string:source),let id=parts.queryItems?.first(where:{$0.name=="id"})?.value,
           let photo=memories.photos.first(where:{$0.id==id}),let src=photo.src {cache="/"+src;bundled=src}
        if bundled.hasPrefix("assets/"),!bundled.contains(".."),Bundle.main.url(forResource:String(bundled.dropFirst(7)),withExtension:nil,subdirectory:"default") != nil {verifiedMedia.insert(source);return true}
        if vault.exists("image:"+cache){verifiedMedia.insert(source);return true}
        return false
    }
    func prefetch()async {
        guard !prefetching else{return};prefetching=true;defer{prefetching=false}
        let sources=memories.photos.map(\.imageURL)+songs.compactMap(\.artworkUrl)+(momentSong?.artworkUrl.map{[$0]} ?? [])+wishes.compactMap{$0.photoId.map{"/api/together-photo?kind=bucket&id="+$0}}
        var seen=Set<String>()
        let missing=sources.filter{ !$0.isEmpty && seen.insert($0).inserted && !isImageCached($0) }
        var index=0
        while index < missing.count {
            guard online,!locked else{return}
            let batch=Array(missing[index..<min(index+3,missing.count)])
            index += batch.count
            await withTaskGroup(of:Void.self){ group in
                for source in batch {group.addTask{ [weak self] in _ = await self?.image(source) }}
            }
        }
    }
    func search(_ query:String)async throws->[Song]{
        var parts=URLComponents();parts.queryItems=[URLQueryItem(name:"q",value:query)]
        let path="/api/music-search?"+(parts.percentEncodedQuery ?? "").replacingOccurrences(of:"+",with:"%2B")
        let data:Data
        if !online,let saved=vault.read("search:"+path){data=saved}else{data=try await request(path);try vault.write("search:"+path,data)}
        let list=try JSONDecoder().decode(SongList.self,from:data)
        for song in list.tracks{try vault.save("song:\(song.trackId)",song)};return list.tracks
    }
    func translate(_ text:String,source:String,tone:String,targets:[String])async throws {
        let body:[String:Any]=["text":text,"source":source,"tone":tone,"targets":targets,"speaker":actor=="asnat" ? "female":"male","recipient":actor=="asnat" ? "male":"female"]
        let encoded=try JSONSerialization.data(withJSONObject:body,options:[.sortedKeys])
        let key="translation:"+SHA256.hash(data:encoded).map{String(format:"%02x",$0)}.joined()
        let data:Data
        if !online,let saved=vault.read(key){data=saved}else{data=try await request("/api/translation",body:encoded);try vault.write(key,data)}
        translations=try JSONDecoder().decode(TranslationList.self,from:data).translations
        try vault.save("translations:"+actor,translations)
        var history=vault.value("translation-history:"+actor,as:[TranslationRecord].self) ?? []
        history.insert(TranslationRecord(id:UUID().uuidString,text:text,results:translations),at:0)
        try vault.save("translation-history:"+actor,Array(history.prefix(30)))
    }
}
struct SongList:Decodable {var tracks:[Song]; var moment:Song?}
struct WishList:Decodable {var bucketList:[Wish]}
struct TranslationList:Decodable {var translations:[Translation]}
struct TranslationRecord:Codable,Identifiable {var id:String;var text:String;var results:[Translation]}
