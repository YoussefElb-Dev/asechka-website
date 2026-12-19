import XCTest
import CryptoKit
@testable import Asechka

final class UniverseTests:XCTestCase {
    @MainActor func testDateSpinRequiresAnOpenIdeaInTheCurrentFilter() throws {
        let store = UniverseStore(previewFixture: true)
        try store.saveDateIdea(title: "Movie night", category: "movie", note: "", done: true)
        try store.saveDateIdea(title: "Cafe", category: "food", note: "", done: false)
        let before = store.pending.count
        XCTAssertThrowsError(try store.pickDateIdea(category: "movie"))
        XCTAssertThrowsError(try store.pickDateIdea(category: "show"))
        XCTAssertEqual(store.pending.count, before)
        try store.pickDateIdea(category: "food")
        try store.pickDateIdea()
        XCTAssertEqual(store.pending.count, before + 2)
    }
    @MainActor func testWidgetExtensionIsActuallyEmbedded()throws {
        XCTAssertTrue(WidgetBridge.extensionPresent,"The installed app must retain its actual WidgetKit extension, not just gallery previews")
        let plugins=try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let urls=try FileManager.default.contentsOfDirectory(at:plugins,includingPropertiesForKeys:nil)
        let widget=try XCTUnwrap(urls.first{$0.lastPathComponent=="AsechkaWidgets.appex"})
        let bundle=try XCTUnwrap(Bundle(url:widget))
        XCTAssertEqual(bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String,Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String)
        XCTAssertNotNil(bundle.executableURL)
    }
    func testHorizontalWidgetColumnsUseTheSameSavedCountersAndDay()throws {
        var v=WidgetSnapshot();v.saved=1;v.asnat=128;v.youssef=116;v.actor="youssef"
        v.ledger=["2026-10-27":["asechka":12,"me":8]];v.quotes=["First little thought","Second little thought"]
        let before=try XCTUnwrap(BookDates.instant("2026-10-28T03:59:59Z"))
        let totals=WidgetPresentation(kind:2,date:before,snapshot:v)
        XCTAssertEqual(totals.leftLabel,"Asnat");XCTAssertEqual(totals.leftValue,"128 ♡")
        XCTAssertEqual(totals.rightLabel,"Youssef");XCTAssertEqual(totals.rightValue,"116 ♡")
        let today=WidgetPresentation(kind:3,date:before,snapshot:v)
        XCTAssertEqual(today.leftValue,"12 ♡");XCTAssertEqual(today.rightValue,"8 ♡")
        let tomorrow=WidgetPresentation(kind:3,date:before.addingTimeInterval(1),snapshot:v)
        XCTAssertEqual(tomorrow.leftValue,"0 ♡");XCTAssertEqual(tomorrow.rightValue,"0 ♡")
        XCTAssertEqual(WidgetPresentation(kind:1,date:before,snapshot:v).leftLabel,"Youssef")
        let quote=WidgetPresentation(kind:0,date:before,snapshot:v)
        XCTAssertNotEqual(quote.quote,WidgetPresentation(kind:0,date:before.addingTimeInterval(21600),snapshot:v).quote)
        XCTAssertEqual(WidgetPresentation.titles.count,10)
    }
    func testTimeAndMoodWidgetPresentationAndBackgroundStorage()throws {
        var v=WidgetSnapshot();v.saved=1;v.actor="asnat"
        v.since=try XCTUnwrap(BookDates.instant("2026-10-16T19:41:00Z")).timeIntervalSince1970
        v.startedTalkingAt="2026-09-27"
        v.partnerName="Youssef";v.partnerMoodId="kiss";v.partnerMoodSymbol="💋";v.partnerMoodLabel="Kiss"
        v.ownName="Asnat";v.ownMoodSymbol="💭";v.ownMoodLabel="Thinking"
        v.pinnedNoteText="Always my favorite place.";v.pinnedNoteAuthor="youssef"
        v.songTitle="Lover";v.songArtist="Taylor Swift"
        let now=try XCTUnwrap(BookDates.instant("2026-12-04T20:00:00Z"))
        let pres=WidgetPresentation(kind:4,date:now,snapshot:v)
        XCTAssertEqual(pres.elapsedDays,49)
        XCTAssertEqual(pres.breakdownText,"1m · 18d")
        XCTAssertEqual(pres.talkingDateShort,"Sep 27")
        XCTAssertGreaterThanOrEqual(pres.talkingDays,68)
        XCTAssertEqual(pres.nextMonthInfo.dateText,"Dec 16")
        XCTAssertEqual(pres.nextYearInfo.dateText,"Oct 16")
        XCTAssertEqual(pres.nextMilestoneInfo.label,"50d")
        XCTAssertEqual(pres.primaryMoodChip,"💋 Youssef · Sending a kiss")
        // Strictly partner-only mood: never falls back to own mood when partner mood is absent
        var onlyOwn=v;onlyOwn.partnerMoodId="";onlyOwn.partnerMoodLabel="";onlyOwn.partnerVibe="";onlyOwn.partnerStatus=""
        XCTAssertTrue(WidgetPresentation(kind:6,date:now,snapshot:onlyOwn).primaryMoodChip.isEmpty)
        // When Youssef is signed in, widgets show Asnat's mood (never Youssef's own mood)
        var asYoussef=v;asYoussef.actor="youssef";asYoussef.ownName="Youssef";asYoussef.partnerName="Asnat"
        asYoussef.partnerMoodId="miss-you";asYoussef.partnerMoodSymbol="🥺";asYoussef.partnerMoodLabel="Missing you"
        let yPres=WidgetPresentation(kind:6,date:now,snapshot:asYoussef)
        XCTAssertEqual(yPres.resolvedPartnerName,"Asnat")
        XCTAssertEqual(yPres.primaryMoodChip,"🥺 Asnat · Missing you")
        XCTAssertEqual(WidgetPresentation(kind:7,date:now,snapshot:v).pinnedAuthorDisplay,"Youssef")
        XCTAssertEqual(WidgetPresentation(kind:8,date:now,snapshot:v).leftValue,"Lover")
        XCTAssertEqual(WidgetPresentation(kind:9,date:now,snapshot:v).leftValue,"Dec 16")
        // Verify shared & per-widget background storage + photo frame zoom/offset clamping
        let sampleAll=Data([0xFF,0xD8,0xFF,0xE0,0x01,0x02])
        let sampleOne=Data([0xFF,0xD8,0xFF,0xE0,0x09,0x08])
        defer {
            WidgetSnapshot.saveBackgroundImage(nil,for:nil)
            WidgetSnapshot.saveBackgroundImage(nil,for:4)
        }
        WidgetSnapshot.saveBackgroundImage(sampleAll,for:nil)
        WidgetSnapshot.savePhotoFrame(WidgetPhotoFrame(scale:1.75,offsetX:0.4,offsetY:-0.3),for:nil)
        XCTAssertEqual(WidgetSnapshot.loadBackgroundData(for:2),sampleAll)
        XCTAssertEqual(WidgetSnapshot.photoFrame(for:2).scale,1.75,accuracy:0.001)
        WidgetSnapshot.saveBackgroundImage(sampleOne,for:4)
        WidgetSnapshot.savePhotoFrame(WidgetPhotoFrame(scale:5.0,offsetX:-2.0,offsetY:2.0),for:4)
        XCTAssertEqual(WidgetSnapshot.loadBackgroundData(for:4),sampleOne)
        XCTAssertEqual(WidgetSnapshot.photoFrame(for:4).scale,3.0,accuracy:0.001)
        XCTAssertEqual(WidgetSnapshot.photoFrame(for:4).offsetX,-1.0,accuracy:0.001)
        XCTAssertEqual(WidgetSnapshot.photoFrame(for:4).offsetY,1.0,accuracy:0.001)
        WidgetSnapshot.saveBackgroundImage(nil,for:4)
        XCTAssertEqual(WidgetSnapshot.loadBackgroundData(for:4),sampleAll)
    }
    @MainActor func testAppWritesARealSharedWidgetSnapshot()throws {
        let store=UniverseStore(previewFixture:true)
        store.heartDays=[HeartLedger.day():["asechka":128,"me":116]]
        XCTAssertNotNil(WidgetSnapshot.storageURL,"The app and widget targets must both retain the App Group entitlement")
        WidgetBridge.refresh(store)
        let saved=WidgetSnapshot.load()
        XCTAssertGreaterThan(saved.saved,0)
        XCTAssertEqual(saved.asnat,128);XCTAssertEqual(saved.youssef,116)
        XCTAssertEqual(saved.ledger,store.heartDays)
    }
    func testSideloadedWidgetFindsOnlyItsProvisionedSharedGroup()throws {
        let profile:[String:Any] = ["Entitlements":["com.apple.security.application-groups":["group.TEAM.app.asechka.shared","group.unrelated.other","group.TEAM.app.asechka.shared"]]]
        let plist=try PropertyListSerialization.data(fromPropertyList:profile,format:.xml,options:0)
        let signedProfile=Data([48,130,1,0])+plist+Data([0,1,2])
        XCTAssertEqual(WidgetSnapshot.provisionedGroups(in:signedProfile),["group.TEAM.app.asechka.shared"])
        XCTAssertEqual(WidgetSnapshot.provisionedGroups(in:Data("not a profile".utf8)),[])
        let binary=try PropertyListSerialization.data(fromPropertyList:profile,format:.binary,options:0)
        XCTAssertEqual(WidgetSnapshot.provisionedGroups(in:binary),["group.TEAM.app.asechka.shared"])
    }
    func testWidgetAcceptsSignerReplacingGroupWithContainingAppIdentifier()throws {
        let renamed="group.app.asechka.ios.EXAMPLETEAM"
        let profile:[String:Any] = ["Entitlements":["com.apple.security.application-groups":[renamed,"group.unrelated.other",renamed,"group.app.asechka.*"]]]
        for format in [PropertyListSerialization.PropertyListFormat.xml,.binary] {
            let data=try PropertyListSerialization.data(fromPropertyList:profile,format:format,options:0)
            XCTAssertEqual(WidgetSnapshot.provisionedGroups(in:data),[renamed])
        }
    }
    @MainActor func testMessagesAreLimitedDurableAndCloseOnlyOnce()throws {
        let store=UniverseStore(previewFixture:true)
        for i in 1...3{try store.sendMessage("A little message \(i)")}
        XCTAssertThrowsError(try store.sendMessage("A fourth"))
        XCTAssertEqual(store.littleMessages.count,3);XCTAssertEqual(store.pending.count,3)
        let first=try XCTUnwrap(store.littleMessages.first);store.choose("youssef")
        XCTAssertEqual(store.incomingMessage?.id,first.id)
        try store.closeMessage(first);XCTAssertNotEqual(store.incomingMessage?.id,first.id)
        store.restore();XCTAssertNil(store.littleMessages.first{$0.id==first.id}?.text)
        XCTAssertTrue(store.vault.value("closed-messages",as:[String].self)?.contains(first.id)==true)
        XCTAssertEqual(store.pending.count,4)
    }
    func testWidgetDayBoundaryAndSnapshotRoundTrip()throws {
        var value=WidgetSnapshot();value.actor="youssef";value.asnat=45;value.youssef=98;value.ledger=["2026-10-27":["me":2,"asechka":4]]
        let decoded=try JSONDecoder().decode(WidgetSnapshot.self,from:JSONEncoder().encode(value));XCTAssertEqual(decoded.asnat,45);XCTAssertEqual(decoded.ledger,value.ledger)
        XCTAssertEqual(SharedHeartStreak.day(try XCTUnwrap(BookDates.instant("2026-10-28T03:59:59Z"))),"2026-10-27")
        XCTAssertEqual(SharedHeartStreak.day(try XCTUnwrap(BookDates.instant("2026-10-28T04:00:00Z"))),"2026-10-28")
    }

    @MainActor func testNormalReopenAndRapidHeartsPreserveOfflineData()async throws {
        let universe=UniverseStore(previewFixture:true)
        let photos=universe.memories.posts.count
        universe.requireCode()
        XCTAssertFalse(universe.requiresCode,"Normal reopening has no app-password gate")
        await universe.login("wrong")
        XCTAssertFalse(universe.requiresCode)
        XCTAssertNotNil(universe.doorError)
        await universe.login("123456")
        XCTAssertFalse(universe.requiresCode)
        for _ in 0..<1000{try universe.sendHeart()}
        await universe.finishHeartSaves()
        XCTAssertEqual(universe.pending.count,1,"A burst coalesces into one durable batch")
        let body=try XCTUnwrap(JSONSerialization.jsonObject(with:universe.pending[0].body) as? [String:Any])
        XCTAssertEqual(body["count"] as? Int,1000)
        XCTAssertEqual(universe.heartDays[HeartLedger.day()]?["asechka"],1000)
        XCTAssertEqual(universe.vault.value("outbox",as:[PendingChange].self)?.count,1)
        universe.requireCode()
        XCTAssertFalse(universe.requiresCode)
        XCTAssertEqual(universe.memories.posts.count,photos)
        XCTAssertEqual(universe.pending.count,1,"Relocking keeps every queued heart")
        await universe.forceRefresh()
        XCTAssertFalse(universe.requiresCode,"Refreshing must not introduce an app-password screen")
    }
    func testSharedStreakAndStackingLivesMatchWebsiteFixtures()throws {
        let url=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"heart-streak-cases",withExtension:"json"))
        let cases=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [[String:Any]])
        for c in cases {
            var days=c["heartDays"] as? [String:[String:Int]] ?? [:]
            var cursor=c["through"] as? String ?? ""
            while !cursor.isEmpty && cursor>="2026-10-26" {days[cursor]=["me":1];cursor=HeartLedger.previous(cursor)}
            let r=SharedHeartStreak.calculate(days,today:try XCTUnwrap(c["today"] as? String))
            let name=c["name"] as? String ?? ""
            XCTAssertEqual(r.days,c["days"] as? Int,name);XCTAssertEqual(r.lives,c["lives"] as? Int,name)
            XCTAssertEqual(r.todayComplete,c["complete"] as? Bool,name)
            XCTAssertEqual(r.protectedDays,c["protected"] as? [String] ?? [],name)
            XCTAssertEqual(r.lastResetOn,c["reset"] as? String,name)
        }
    }

    func testDeferredHeartSavesKeepOrderWithOtherEdits()async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let vault=try Vault(directory:folder,key:SymmetricKey(size:.bits256))
        defer{try? FileManager.default.removeItem(at:folder)}
        for count in 1...150 {vault.saveDeferred("outbox",[count]){_ in}}
        try vault.save("outbox",[150,999])
        await vault.drain()
        XCTAssertEqual(vault.value("outbox",as:[Int].self),[150,999],"An older background heart save must never overwrite a later post or acknowledgement")
        vault.saveDeferred("outbox",[151,999]){_ in}
        await vault.drain()
        XCTAssertEqual(vault.value("outbox",as:[Int].self),[151,999])
    }
    func testHeartCountsStreakAndEasternMidnight()throws {
        var days:[String:[String:Int]]=["2026-10-31":["me":2,"asechka":1],"2026-11-01":["me":15,"asechka":4]]
        XCTAssertEqual(HeartLedger.streak(days,who:"me",today:"2026-11-02"),2)
        XCTAssertEqual(HeartLedger.streak(days,who:"both",today:"2026-11-02"),2)
        XCTAssertEqual(HeartLedger.streak(days,who:"me",today:"2026-11-03"),0)
        XCTAssertEqual(HeartLedger.day(try XCTUnwrap(BookDates.instant("2026-11-02T04:59:59Z"))),"2026-11-01")
        let body:[String:Any]=["operationId":"saved","from":"me","day":"2026-11-01","count":80]
        HeartLedger.apply(body,to:&days,receipts:["saved"],createdAt:"");XCTAssertEqual(days["2026-11-01"]?["me"],15)
        HeartLedger.apply(body,to:&days,receipts:[],createdAt:"");XCTAssertEqual(days["2026-11-01"]?["me"],95)
    }
    func testBookProjectionKeepsRecipesPhotosRatingsAndOtherEntries() {
        var book:[String:Any]=["version":1,"recipes":[],"victories":[],"jokes":[]]
        let saved:[String:Any]=["action":"saveRecipe","id":"recipe","operationId":"photo-id","title":"Our meal","ingredients":"Rice\nWater","steps":"Cook together","note":"","tried":true,"ratings":["me":4,"asechka":5],"photo":"data:image/jpeg;base64,test"]
        BookProjection.apply(saved,to:&book,createdAt:"2026-10-22T12:00:00Z")
        BookProjection.apply(saved,to:&book,createdAt:"2026-10-22T12:00:00Z")
        var recipes=book["recipes"] as? [[String:Any]] ?? []
        XCTAssertEqual(recipes.count,1);XCTAssertEqual(recipes[0]["photoId"] as? String,"photo-id")
        XCTAssertEqual((recipes[0]["ratings"] as? [String:Int])?["asechka"],5)
        BookProjection.apply(["action":"saveJoke","id":"joke","operationId":"joke-revision","title":"Our phrase","meaning":"Only us"],to:&book,createdAt:"2026-10-22T12:00:00Z")
        BookProjection.apply(["action":"saveRecipe","id":"recipe","operationId":"new-revision","removePhoto":true],to:&book,createdAt:"2026-10-22T13:00:00Z")
        recipes=book["recipes"] as? [[String:Any]] ?? []
        XCTAssertTrue(recipes[0]["photoId"] is NSNull);XCTAssertEqual(recipes[0]["ingredients"] as? String,"Rice\nWater")
        BookProjection.apply(["action":"removeRecipe","id":"recipe","operationId":"remove"],to:&book,createdAt:"")
        XCTAssertEqual((book["recipes"] as? [[String:Any]])?.count,0)
        XCTAssertEqual((book["jokes"] as? [[String:Any]])?.count,1)
    }
    func testConversationDateAndKeepsakeEditsPreserveCoupleBeginning() throws {
        let file=try XCTUnwrap(Bundle.main.url(forResource:"keepsakes",withExtension:"json",subdirectory:"default"))
        var data=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:file)) as? [String:Any])
        let start=(data["since"] as? [String:Any])?["startedAt"] as? String
        BookProjection.apply(["action":"saveSince","id":"since","operationId":"edit","startedTalkingAt":"2026-09-27"],to:&data,createdAt:"")
        XCTAssertEqual((data["since"] as? [String:Any])?["startedAt"] as? String,start)
        XCTAssertNil(BookDates.day("2026-02-30"));XCTAssertEqual(BookDates.dayString(try XCTUnwrap(BookDates.day("2026-09-27"))),"2026-09-27")
        let began=try XCTUnwrap(BookDates.instant("2026-10-16T19:41:00.000Z"))
        let now=try XCTUnwrap(BookDates.instant("2026-10-22T12:00:00Z"))
        XCTAssertEqual(BookDates.dayString(BookDates.next(began,yearly:false,now:now)),"2026-11-16")
        XCTAssertEqual(BookDates.dayString(BookDates.next(began,yearly:true,now:now)),"2027-10-16")
    }
    func testBundledPhotosDecodeWithoutInternet()throws {
        var previous = -1
        var used=Set<Int>()
        for index in 0..<2000 {
            let next=QuoteBackgrounds.next(index % 2 == 0 ? "Repeated quote ♡":"Quote \(index) 😀",after:previous)
            XCTAssertNotEqual(next,previous);XCTAssertTrue((0..<10).contains(next));used.insert(next);previous=next
        }
        XCTAssertEqual(used.count,10)
        for index in 0..<10 {
            let src=QuoteBackgrounds.source(index)
            let url=try XCTUnwrap(Bundle.main.url(forResource:String(src.dropFirst(7)),withExtension:nil,subdirectory:"default"),src)
            XCTAssertNotNil(CachedPhoto.thumbnail(try Data(contentsOf:url)),src)
        }
        let file=try XCTUnwrap(Bundle.main.url(forResource:"memories",withExtension:"json",subdirectory:"default"))
        let memories=try JSONDecoder().decode(Memories.self,from:Data(contentsOf:file))
        XCTAssertFalse(memories.photos.isEmpty)
        for photo in memories.photos {
            let src=try XCTUnwrap(photo.src)
            let url=try XCTUnwrap(Bundle.main.url(forResource:String(src.dropFirst(7)),withExtension:nil,subdirectory:"default"),src)
            XCTAssertNotNil(CachedPhoto.thumbnail(try Data(contentsOf:url)),src)
        }
    }
    func pending(_ body:[String:Any])throws->PendingChange {
        PendingChange(id:UUID().uuidString,path:"/api/memories",body:try JSONSerialization.data(withJSONObject:body),createdAt:"2026-10-18T12:00:00Z")
    }
    func testBothProfilesAndIdempotentComments()throws {
        var data=Memories();data.quotes=[Post(id:"first",date:"2026-10-18",text:"Our little us")]
        for actor in ["asnat","youssef"] {Projection.apply(try pending(["action":"setLike","kind":"quote","id":"first","actor":actor,"liked":true,"operationId":UUID().uuidString]),to:&data)}
        XCTAssertEqual(data.quotes[0].social?.likes,["asnat":true,"youssef":true])
        let comment=try pending(["action":"addComment","kind":"quote","id":"first","actor":"asnat","text":"♡ أحبك","operationId":"comment"])
        Projection.apply(comment,to:&data);Projection.apply(comment,to:&data)
        XCTAssertEqual(data.quotes[0].social?.comments.count,1)
        XCTAssertEqual(data.quotes[0].social?.comments[0].author,"asnat")
        Projection.apply(try pending(["action":"removeComment","kind":"quote","id":"first","actor":"asnat","commentId":"comment","operationId":"remove"]),to:&data)
        XCTAssertTrue(data.quotes[0].social?.comments.isEmpty==true)
    }
    func testOfflinePhotoThenCaptionEditRetainsConversation()throws {
        var data=Memories()
        Projection.apply(try pending(["action":"addPhoto","date":"2026-08-05","caption":"Birthday","author":"asnat","photo":"data:image/jpeg;base64,abc","operationId":"new"]),to:&data)
        XCTAssertEqual(data.photos[0].src,"assets/photos/2026/08/new.jpg")
        Projection.apply(try pending(["action":"setLike","kind":"photo","id":"new","actor":"youssef","liked":true,"operationId":"like"]),to:&data)
        Projection.apply(try pending(["action":"updatePhoto","date":"2026-08-05","caption":"A birthday to remember","id":"new","operationId":"edit"]),to:&data)
        XCTAssertEqual(data.photos[0].caption,"A birthday to remember")
        XCTAssertEqual(data.photos[0].social?.likes["youssef"],true)
        XCTAssertEqual(data.photos[0].editVersion,"local:edit")
        XCTAssertTrue(data.photos[0].imageURL.contains("id=new&v=edit"))
    }
    func testDecodingOriginalAndLegacyPosts()throws {
        let json=Data(#"{"version":1,"quotes":["a legacy quote",{"id":"quote","date":"2026-10-18","text":"A newer quote","social":{"likes":{"asnat":true}}}],"photos":[]}"#.utf8)
        let data=try JSONDecoder().decode(Memories.self,from:json)
        XCTAssertEqual(data.quotes.count,2);XCTAssertEqual(data.quotes[0].text,"a legacy quote")
        XCTAssertEqual(data.quotes[1].social?.comments,[])
    }
    func testEncryptedStorageRoundTripAndTamperDetection()throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:folder)}
        let vault=try Vault(directory:folder,key:SymmetricKey(size:.bits256))
        let plain=Data("a private little draft ♡".utf8)
        try vault.write("draft",plain);XCTAssertEqual(vault.read("draft"),plain)
        let file=try XCTUnwrap(FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil).first)
        var bytes=try Data(contentsOf:file);XCTAssertNil(String(data:bytes,encoding:.utf8))
        bytes[bytes.count-1] ^= 1;try bytes.write(to:file);XCTAssertNil(vault.read("draft"))
    }
}
