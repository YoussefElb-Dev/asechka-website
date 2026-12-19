import SwiftUI

struct BookRoute:Identifiable {let id=UUID();var personal:Bool;var chapter:Int}
enum HeartLedger {
    static func day(_ date:Date=Date())->String {BookDates.dayString(date)}
    static func previous(_ day:String)->String {guard let date=BookDates.day(day),let previous=BookDates.calendar.date(byAdding:.day,value:-1,to:date)else{return ""};return self.day(previous)}
    static func streak(_ days:[String:[String:Int]],who:String,today:String=day())->Int {
        func sent(_ day:String)->Bool {who=="both" ? (days[day]?["me"] ?? 0)>0 && (days[day]?["asechka"] ?? 0)>0 : (days[day]?[who] ?? 0)>0}
        var cursor=sent(today) ? today:previous(today),count=0
        while sent(cursor){count+=1;cursor=previous(cursor)};return count
    }
    static func apply(_ body:[String:Any],to days:inout [String:[String:Int]],receipts:Set<String>,createdAt:String) {
        guard let op=body["operationId"] as? String,!receipts.contains(op),let from=body["from"] as? String else{return}
        let date=body["day"] as? String ?? day(BookDates.instant(createdAt) ?? Date())
        days[date,default:[:]][from,default:0]+=body["count"] as? Int ?? 1
    }
}

struct HomeHub:View {
    @State private var filmCamera=false
    @State private var timeVault=false
    @State private var musicSearch=false
    @State private var statusNoteEditor=false
    @State private var statusNoteDraft=""
    @State private var promptHistorySheet=false
    @State private var widgetGallerySheet=false
    @State private var promptDraft=""
    @State private var promptSavedNote=""
    @State private var recapExpanded=false
    @State private var bestDay: MonthlyRecapBestDay?
    @State private var promptOwner=""
    @AppStorage("chosen-home-widgets") private var chosenWidgets="4"
    @State private var widgetStyleRevision=WidgetSnapshot.loadStyleConfig().revision
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("motion-paused") private var paused=false
    @Environment(\.dynamicTypeSize) private var textSize
    var open:(BookRoute)->Void
    var openHistory:()->Void
    var openJar:()->Void = {}
    private var from:String{universe.actor=="asnat" ? "asechka":"me"}
    private var other:String{from=="me" ? "asechka":"me"}
    static let vibes:[(String,String,String)] = [
        ("miss-you","🥺","Miss you"),
        ("goodnight","🌙","Goodnight"),
        ("thinking","💭","Thinking"),
        ("proud","✨","Proud"),
        ("kiss","💋","Kiss")
    ]
    static func vibeMeta(_ key:String)->(String,String) {
        if let v=vibes.first(where:{$0.0==key}){return (v.1,v.2)}
        return ("♡","Thinking of you")
    }
    private func activeVibe(for key:String)->HeartVibeInfo? {
        guard let info=universe.heartVibes[key],!info.vibe.isEmpty else{return nil}
        if let sent=BookDates.instant(info.sentAt),Date().timeIntervalSince(sent)>86_400{return nil}
        return info
    }
    private func activeStatusNote(for key:String)->StatusNoteInfo? {
        guard let info=universe.statusNotes[key],!info.text.isEmpty else{return nil}
        if let sent=BookDates.instant(info.sentAt),Date().timeIntervalSince(sent)>86_400{return nil}
        return info
    }
    @ViewBuilder private func vibeBadges(myVibe:HeartVibeInfo?,partnerVibe:HeartVibeInfo?)->some View {
        if let partnerVibe {
            Text("\(partnerVibe.symbol) \(universe.partner): \(partnerVibe.label)")
                .font(.system(size:11,weight:.semibold)).foregroundColor(Palette.purple)
                .padding(.horizontal,10).padding(.vertical,4)
                .background(Color.white.opacity(0.7),in:Capsule())
                .lineLimit(1)
        }
        if let myVibe {
            Text("You: \(myVibe.symbol) \(myVibe.label)")
                .font(.system(size:11,weight:.semibold)).foregroundColor(.white)
                .padding(.horizontal,10).padding(.vertical,4)
                .background(Palette.purple,in:Capsule())
                .lineLimit(1)
        }
    }
    private var routes:[(String,String,String,Bool,Int)]{[
        ("Secret vocab","Our inside-joke dictionary","text.book.closed",false,0),
        ("Open when…","A letter for every feeling","envelope",true,1),
        ("Little things","Things we love about us","heart",true,2),
        ("Our beginning","Since that little yes","infinity",true,0)]}
    private static let todayFormatter:DateFormatter = {
        let f=DateFormatter(); f.dateFormat="EEE, MMM d"; return f
    }()
    private var totalHearts:Int {
        universe.heartDays.values.reduce(0){$0+($1["me"] ?? 0)+($1["asechka"] ?? 0)}
    }
    private func togetherMilestone(days:Int)->(label:String,remaining:Int,progress:CGFloat) {
        let marks=[50,100,150,180,200,250,300,365,500,730,1000,1095,1460,1825]
        let next=marks.first{$0>days} ?? (((days/365)+1)*365)
        let prev=marks.last{$0<=days} ?? 0
        let remaining=max(1,next-days)
        let progress=min(1.0,max(0.08,CGFloat(days-prev)/CGFloat(max(1,next-prev))))
        let label = next==365 ? "1 yr" : (next%365==0 ? "\(next/365)y" : "\(next)d")
        return (label,remaining,progress)
    }
    private var greetingLine:String {
        let hour=Calendar.current.component(.hour,from:Date())
        let salute = hour < 5 ? "Late night thoughts," : hour < 12 ? "Good morning," : hour < 17 ? "Good afternoon," : hour < 22 ? "Good evening," : "Sweet night,"
        return "\(salute) \(universe.name) ♡"
    }
    private var todayStamp:String {
        Self.todayFormatter.string(from:Date())
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack(alignment:.firstTextBaseline){
                Text(greetingLine)
                    .font(.system(size:13,weight:.semibold))
                    .foregroundColor(Palette.ink.opacity(0.84))
                Spacer()
                Text(todayStamp)
                    .font(.system(size:11,weight:.medium))
                    .foregroundColor(Palette.muted)
            }
            .padding(.horizontal,4)
            digestBanner
            heartCard
            dailyPromptCard
            vibeRow
            let cameraLayout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:10))
            cameraLayout {
                Button { filmCamera=true;Touch.tap() } label: {
                    VStack(alignment:.leading,spacing:8){
                        HStack{
                            Image(systemName:"camera.fill")
                                .font(.system(size:14,weight:.semibold))
                                .foregroundColor(Palette.purple)
                                .frame(width:30,height:30)
                                .background(Color.white.opacity(0.78),in:Circle())
                            Spacer()
                            Image(systemName:"arrow.up.right")
                                .font(.system(size:11,weight:.semibold))
                                .foregroundColor(Palette.purple.opacity(0.6))
                        }
                        VStack(alignment:.leading,spacing:3){
                            Text("Our disposable camera")
                                .font(.system(size:13.5,weight:.semibold))
                                .foregroundColor(Palette.ink)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                            Text(universe.cameraBadge)
                                .font(.system(size:10.5))
                                .foregroundColor(Palette.purple.opacity(0.85))
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                        }
                    }
                    .padding(13)
                    .frame(maxWidth:.infinity,minHeight:108,maxHeight:.infinity,alignment:.topLeading)
                    .background(Palette.lavender,in:RoundedRectangle(cornerRadius:20,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:20,style:.continuous).stroke(Palette.purple.opacity(0.10),lineWidth:1))
                }
                Button { timeVault=true;Touch.tap() } label: {
                    VStack(alignment:.leading,spacing:8){
                        HStack{
                            Image(systemName:"lock.shield.fill")
                                .font(.system(size:14,weight:.semibold))
                                .foregroundColor(Palette.ink)
                                .frame(width:30,height:30)
                                .background(Color.white.opacity(0.78),in:Circle())
                            Spacer()
                            Image(systemName:"arrow.up.right")
                                .font(.system(size:11,weight:.semibold))
                                .foregroundColor(Palette.ink.opacity(0.45))
                        }
                        VStack(alignment:.leading,spacing:3){
                            Text("Time vault")
                                .font(.system(size:13.5,weight:.semibold))
                                .foregroundColor(Palette.ink)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                            Text(universe.vaultBadge)
                                .font(.system(size:10.5))
                                .foregroundColor(Palette.muted)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                        }
                    }
                    .padding(13)
                    .frame(maxWidth:.infinity,minHeight:108,maxHeight:.infinity,alignment:.topLeading)
                    .background(Palette.blue,in:RoundedRectangle(cornerRadius:20,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:20,style:.continuous).stroke(Palette.purple.opacity(0.10),lineWidth:1))
                }
                .accessibilityLabel("Time vault")
                .accessibilityValue(universe.vaultBadge)
            }
            .fixedSize(horizontal:false,vertical:true)
            pinnedJarCard
            sinceCard
            monthlyRecapCard
            momentSongCard
            if !universe.throwbackText.isEmpty { throwbackCard }
            chosenWidgetsSection
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:textSize.isAccessibilitySize ? 1:2),spacing:7){ForEach(routes.indices,id:\.self){index in
                let route=routes[index]
                Button{Touch.tap();open(BookRoute(personal:route.3,chapter:route.4))}label:{Label(route.0,systemImage:route.2).font(.system(size:12,weight:.medium)).foregroundColor(Palette.purple).multilineTextAlignment(.center).frame(maxWidth:.infinity,minHeight:44).padding(.horizontal,5).background(Palette.surface,in:RoundedRectangle(cornerRadius:16,style:.continuous)).overlay(RoundedRectangle(cornerRadius:16,style:.continuous).stroke(Palette.purple.opacity(0.09),lineWidth:1))}.accessibilityLabel(route.0).accessibilityHint(route.1)
            }}
            HomeLocationCard(model:universe.liveLocation,onNudge:{Touch.tap(true);do{try universe.sendNudge();universe.showToast(universe.online ? "Sending" : "Waiting for connection")}catch{universe.error=error.localizedDescription}})
        }
        .sheet(item:$bestDay) { day in
            NavigationStack {
                List {
                    Section(day.day) {
                        Text("Together · \(day.total) hearts")
                        Text("Asnat · \(day.asechka)")
                        Text("Youssef · \(day.me)")
                    }
                }.navigationTitle("Biggest day").toolbar { Button("Done") { bestDay=nil } }
            }
        }
        .padding(.horizontal,16).sheet(isPresented:$filmCamera){FilmView()}.sheet(isPresented:$timeVault){TimeVaultWebView()}.sheet(isPresented:$musicSearch){MusicSearchView(forMoment:true)}.sheet(isPresented:$statusNoteEditor){StatusNoteSheet(draft:$statusNoteDraft)}.sheet(isPresented:$promptHistorySheet){PromptHistorySheet()}.sheet(isPresented:$widgetGallerySheet,onDismiss:{widgetStyleRevision=WidgetSnapshot.loadStyleConfig().revision}){NavigationStack{WidgetGallery(showCloseButton:true)}}
    }
    private var heartCard:some View {
        let baseTotal=totalHearts
        let baseShared=universe.sharedHeartStreak()
        let today=baseShared.today
        let baseMyToday=universe.heartDays[today]?[from] ?? 0
        let basePartnerToday=universe.heartDays[today]?[other] ?? 0
        return VStack(alignment:.center,spacing:10){
            HeartSummaryButton(
                counter:universe.heartCounter,
                from:from,
                partner:universe.partner,
                today:today,
                baseMyToday:baseMyToday,
                basePartnerToday:basePartnerToday,
                baseTotal:baseTotal,
                baseDays:baseShared.days,
                baseLives:baseShared.lives,
                baseTodayComplete:baseShared.todayComplete,
                openHistory:openHistory
            )

            HeartSendButton()
                .padding(.horizontal,4)

            let myVibe=activeVibe(for:from)
            let partnerVibe=activeVibe(for:other)
            if myVibe != nil || partnerVibe != nil {
                ViewThatFits(in:.horizontal){
                    HStack(spacing:6){ vibeBadges(myVibe:myVibe,partnerVibe:partnerVibe) }
                    VStack(spacing:6){ vibeBadges(myVibe:myVibe,partnerVibe:partnerVibe) }
                }
            }
            let myStatus=activeStatusNote(for:from)
            let partnerStatus=activeStatusNote(for:other)
            if myStatus != nil || partnerStatus != nil {
                VStack(spacing:4){
                    if let partnerStatus {
                        Text("💬 \(universe.partner): “\(partnerStatus.text)”")
                            .font(.system(size:11,weight:.medium)).foregroundColor(Palette.ink)
                            .padding(.horizontal,10).padding(.vertical,4)
                            .background(Color.white.opacity(0.82),in:Capsule())
                            .lineLimit(1)
                    }
                    if let myStatus {
                        Text("💬 You: “\(myStatus.text)”")
                            .font(.system(size:11,weight:.medium)).foregroundColor(Palette.purple)
                            .padding(.horizontal,10).padding(.vertical,4)
                            .background(Color.white.opacity(0.82),in:Capsule())
                            .lineLimit(1)
                    }
                }
            }
            StreakShieldBannerView(
                counter:universe.heartCounter,
                from:from,
                partner:universe.partner,
                today:today,
                baseMyToday:baseMyToday,
                basePartnerToday:basePartnerToday,
                baseDays:baseShared.days,
                baseTodayComplete:baseShared.todayComplete
            )
        }
        .padding(.horizontal,14).padding(.vertical,13)
        .background(Palette.lavender,in:RoundedRectangle(cornerRadius:22,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:22,style:.continuous).stroke(Palette.purple.opacity(0.10),lineWidth:1))
    }
    private var vibeRow:some View {
        let selected=activeVibe(for:from)?.vibe
        return ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:6){
                ForEach(Self.vibes,id:\.0){v in
                    let isSelected=selected==v.0
                    Button{Touch.tap(true);do{try universe.sendHeart(vibe:v.0)}catch{universe.error=error.localizedDescription}}label:{
                        Text("\(v.1) \(v.2)")
                            .font(.system(size:11,weight:isSelected ? .semibold:.medium))
                            .padding(.horizontal,10).frame(minHeight:44)
                            .background(isSelected ? Palette.purple:Color.white,in:Capsule())
                            .overlay(Capsule().stroke(isSelected ? Palette.purple:Palette.purple.opacity(0.14),lineWidth:1))
                            .foregroundColor(isSelected ? .white:Palette.ink)
                    }
                    .accessibilityLabel("\(v.2) mood")
                    .accessibilityValue(isSelected ? "Selected" : "")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
                Button{Touch.tap(true);do{try universe.sendHeart(count:10)}catch{universe.error=error.localizedDescription}}label:{
                    Text("+10 ♡")
                        .font(.system(size:11,weight:.semibold))
                        .padding(.horizontal,10).frame(minHeight:44)
                        .background(Palette.lavender,in:Capsule())
                        .overlay(Capsule().stroke(Palette.purple.opacity(0.24),lineWidth:1))
                        .foregroundColor(Palette.purple)
                }
                .accessibilityLabel("Send a burst of 10 hearts")
                Button{Touch.tap(true);do{try universe.sendNudge();universe.showToast(universe.online ? "Sending" : "Waiting for connection")}catch{universe.error=error.localizedDescription}}label:{
                    Text("💫 Nudge")
                        .font(.system(size:11,weight:.semibold))
                        .padding(.horizontal,10).frame(minHeight:44)
                        .background(Color(red:1,green:244/255,blue:250/255),in:Capsule())
                        .overlay(Capsule().stroke(Color(red:240/255,green:205/255,blue:226/255),lineWidth:1))
                        .foregroundColor(Color(red:156/255,green:59/255,blue:114/255))
                }
                .accessibilityLabel("Send a thinking-of-you nudge")
                Button{Touch.tap();statusNoteDraft=activeStatusNote(for:from)?.text ?? "";statusNoteEditor=true}label:{
                    Text("💬 Status")
                        .font(.system(size:11,weight:.semibold))
                        .padding(.horizontal,10).frame(minHeight:44)
                        .background(Palette.blue,in:Capsule())
                        .overlay(Capsule().stroke(Palette.purple.opacity(0.20),lineWidth:1))
                        .foregroundColor(Palette.ink)
                }
                .accessibilityLabel("Set custom status note")
            }.padding(.horizontal,2).padding(.vertical,2)
        }
    }
    private var pinnedJarCard:some View {
        Button{Touch.tap();openJar()}label:{
            VStack(alignment:.leading,spacing:5){
                HStack{Text("PINNED IN OUR LOVE JAR").font(.system(size:10,weight:.bold)).tracking(1.6).foregroundColor(Palette.purple);Spacer();Text("Write ♡").font(.system(size:11,weight:.semibold)).foregroundColor(Palette.purple)}
                if let note=universe.pinnedNote {
                    Text("“\(note.text ?? note.preview)”").font(.system(size:14,weight:.medium)).foregroundColor(Palette.ink).multilineTextAlignment(.leading).lineLimit(3)
                    Text("From \(Post.name(note.from)) · \(note.day)").font(.system(size:11)).foregroundColor(Palette.muted)
                } else {
                    Text("Drop a warm note in our Love Jar and pin it right here on Home. ♡").font(.system(size:13)).foregroundColor(Palette.muted).multilineTextAlignment(.leading)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(14).background(Palette.surface,in:RoundedRectangle(cornerRadius:18)).overlay(RoundedRectangle(cornerRadius:18).stroke(Palette.lavender,lineWidth:1))
        }.buttonStyle(.plain)
    }
    private var promptKey: String { "question-draft:" + universe.actor + ":" + (universe.dailyPrompt?.day ?? "") }
    private var dailyPromptCard:some View {
        let prompt=universe.dailyPrompt
        let myAns=prompt?.answers[universe.actor]
        let otherActor=universe.actor=="asnat" ? "youssef":"asnat"
        let otherAns=prompt?.answers[otherActor]
        let historyCount=prompt?.history?.count ?? 0
        let customCount=prompt?.customQueue?.count ?? 0
        let customTag=prompt?.customBy.map { " · BY \(Post.name($0).uppercased())" } ?? ""
        return VStack(alignment:.leading,spacing:8){
            HStack{
                Text("TODAY’S QUESTION" + customTag).font(.system(size:10,weight:.bold)).tracking(1.6).foregroundColor(Palette.purple)
                Spacer()
                Button{Touch.tap();promptHistorySheet=true}label:{
                    Text(historyCount > 0 ? "Archive (\(historyCount)) & Ask\(customCount > 0 ? " (\(customCount))" : "") ↗" : "Ask custom & Archive ↗")
                        .font(.system(size:11,weight:.semibold))
                        .foregroundColor(Palette.purple)
                }
            }
            Text(prompt?.prompt ?? "Connect to get today’s question.").font(.subheadline.weight(.semibold)).foregroundColor(Palette.ink)
            if prompt?.day != HeartLedger.day() {
                Button("Refresh for today’s question") { Task { await universe.forceRefresh() } }
                    .frame(minHeight:44)
            } else if prompt?.revealed == true {
                VStack(alignment:.leading,spacing:5){
                    Text("Asnat: \(prompt?.answers["asnat"]?.text ?? "")").font(.system(size:13))
                    Text("Youssef: \(prompt?.answers["youssef"]?.text ?? "")").font(.system(size:13))
                }.padding(10).frame(maxWidth:.infinity,alignment:.leading).background(Palette.background,in:RoundedRectangle(cornerRadius:12))
                Button(promptSavedNote.isEmpty ? "Save both answers to Quotes ♡" : promptSavedNote){
                    guard let p=prompt,promptSavedNote.isEmpty else{return}
                    let txt="Q: \(p.prompt)\nAsnat: \(p.answers["asnat"]?.text ?? "")\nYoussef: \(p.answers["youssef"]?.text ?? "")"
                    do{try universe.enqueue("/api/memories",["action":"addQuote","date":HeartLedger.day(),"author":universe.actor,"text":txt,"note":"Today’s Question"])
                        promptSavedNote = universe.online ? "Added to Quotes on this phone" : "Waiting for connection";Touch.tap(true)
                    }catch{universe.error=error.localizedDescription}
                }.font(.system(size:12,weight:.semibold)).foregroundColor(Palette.purple)
            } else if myAns?.answered == true {
                Text(myAns?.text.map { "You answered: “\($0)”" } ?? "You answered.").font(.subheadline).foregroundColor(Palette.ink)
                Text(otherAns?.answered == true ? "Both replied · waiting for sync to reveal" : "Waiting for \(universe.partner) to unlock both answers ♡").font(.system(size:11)).foregroundColor(Palette.muted)
            } else {
                HStack(spacing:8){
                    TextField("Your quick answer…",text:$promptDraft,axis:.vertical).lineLimit(1...4).textFieldStyle(.roundedBorder).font(.body)
                    Button("Send"){
                        do{try universe.answerPrompt(promptDraft);universe.vault.remove(promptOwner);promptDraft="";Touch.tap(true)}catch{universe.error=error.localizedDescription}
                    }.font(.system(size:13,weight:.semibold)).padding(.horizontal,14).padding(.vertical,8).background(Palette.purple,in:Capsule()).foregroundColor(.white).opacity(promptDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? 0.48:1).disabled(promptDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                if otherAns?.answered == true {
                    Text("\(universe.partner) already answered · reply to reveal! ✦").font(.system(size:11,weight:.semibold)).foregroundColor(Palette.purple)
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(14).background(Palette.surface,in:RoundedRectangle(cornerRadius:18)).overlay(RoundedRectangle(cornerRadius:18).stroke(Palette.lavender,lineWidth:1))
        .onChange(of: promptKey, initial: true) { _, key in
            promptOwner = key
            promptDraft = universe.vault.value(key,as:String.self) ?? ""
            promptSavedNote = ""
        }
        .onChange(of: promptDraft) { _, draft in
            guard !promptOwner.isEmpty, promptOwner == promptKey else { return }
            if draft.isEmpty { universe.vault.remove(promptOwner) }
            else { do { try universe.vault.save(promptOwner,draft) } catch { universe.error = error.localizedDescription } }
        }
    }
    private var momentSongCard:some View {
        HStack(spacing:12){
            if let song=universe.momentSong {
                CachedPhoto(source:song.artworkUrl ?? "",living:false).frame(width:52,height:52).clipShape(RoundedRectangle(cornerRadius:12))
                VStack(alignment:.leading,spacing:2){
                    Text("SONG OF THE MOMENT").font(.system(size:9,weight:.bold)).tracking(1.5).foregroundColor(Palette.purple)
                    Text(song.title).font(.system(size:14,weight:.semibold)).lineLimit(1)
                    Text(song.artist + (song.note?.isEmpty == false ? " · \(song.note!)":"")).font(.system(size:11)).foregroundColor(Palette.muted).lineLimit(1)
                }
            } else {
                Image(systemName:"music.note").font(.title3).foregroundColor(Palette.purple).frame(width:44,height:44).background(Palette.lavender,in:RoundedRectangle(cornerRadius:12))
                VStack(alignment:.leading,spacing:2){
                    Text("SONG OF THE MOMENT").font(.system(size:9,weight:.bold)).tracking(1.5).foregroundColor(Palette.purple)
                    Text("Pick the track on repeat right now").font(.system(size:13)).foregroundColor(Palette.muted)
                }
            }
            Spacer()
            Button(universe.momentSong == nil ? "Pick" : "Swap"){musicSearch=true;Touch.tap()}.font(.system(size:12,weight:.semibold)).padding(.horizontal,12).padding(.vertical,7).background(Palette.lavender,in:Capsule()).foregroundColor(Palette.purple)
        }.padding(12).background(Palette.surface,in:RoundedRectangle(cornerRadius:18)).overlay(RoundedRectangle(cornerRadius:18).stroke(Palette.lavender,lineWidth:1))
    }
    @ViewBuilder private var digestBanner:some View {
        let digest = universe.homeDigest()
        if !digest.ids.isEmpty {
            let unreadNotes = digest.noteCount
            let newVoices = digest.voiceCount
            let partnerAnswered = digest.partnerAnswered
            let recentSpin = digest.spin
            if unreadNotes > 0 || newVoices > 0 || partnerAnswered || recentSpin != nil {
                VStack(alignment:.leading,spacing:8){
                    HStack{
                        Text("SINCE YOU WERE LAST HERE").font(.system(size:10,weight:.bold)).tracking(1.5).foregroundColor(Palette.purple)
                        Spacer()
                        Button("Caught up ✓"){
                            Touch.tap()
                            do { try universe.acknowledge(digest) } catch { universe.error = error.localizedDescription }
                        }.font(.footnote.weight(.semibold)).foregroundColor(Palette.purple).frame(minHeight:44)
                    }
                    ScrollView(.horizontal,showsIndicators:false){
                        HStack(spacing:6){
                            if unreadNotes > 0 {
                                Button{Touch.tap();openJar()}label:{
                                    Text("💌 \(unreadNotes) Love Jar \(unreadNotes == 1 ? "note" : "notes")")
                                        .font(.system(size:11,weight:.semibold)).padding(.horizontal,10).padding(.vertical,5)
                                        .background(Color.white,in:Capsule()).foregroundColor(Palette.ink)
                                }
                            }
                            if newVoices > 0 {
                                Button{Touch.tap();openJar()}label:{
                                    Text("🎙️ \(newVoices) new voice \(newVoices == 1 ? "note" : "notes")")
                                        .font(.system(size:11,weight:.semibold)).padding(.horizontal,10).padding(.vertical,5)
                                        .background(Color.white,in:Capsule()).foregroundColor(Palette.purple)
                                }
                            }
                            if partnerAnswered {
                                Text("💭 \(universe.partner) answered today’s question")
                                    .font(.system(size:11,weight:.semibold)).padding(.horizontal,10).padding(.vertical,5)
                                    .background(Color.white,in:Capsule()).foregroundColor(Palette.purple)
                            }
                            if let sp = recentSpin {
                                Text("🎲 Tonight’s pick: \(sp.title)")
                                    .font(.system(size:11,weight:.semibold)).padding(.horizontal,10).padding(.vertical,5)
                                    .background(Color.white,in:Capsule()).foregroundColor(Palette.ink)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth:.infinity,alignment:.leading)
                .background(Palette.lavender,in:RoundedRectangle(cornerRadius:18))
                .overlay(RoundedRectangle(cornerRadius:18).stroke(Palette.purple.opacity(0.18),lineWidth:1))
            }
        }
    }
    @ViewBuilder private var monthlyRecapCard:some View {
        if let recap = universe.monthlyRecap {
            DisclosureGroup(isExpanded:$recapExpanded) {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:100))]) {
                    recapTile(value:recap.hearts.total.formatted(),label:"Hearts ♡")
                    recapTile(value:"\(recap.promptDays)",label:"Q&A days")
                    recapTile(value:"\(recap.loveNotes + recap.voiceNotes)",label:"Notes & voice")
                    recapTile(value:"\(recap.completedPlans + recap.completedDates)",label:"Dates done")
                }
                if let best = recap.bestDay {
                    Button("Biggest day: \(best.day) · \(best.total.formatted()) ♡") { bestDay=best }.frame(minHeight:44)
                }
            } label: {
                Text("\(recap.label) · \(recap.activeDays) active days").font(.subheadline.weight(.semibold)).frame(minHeight:44)
            }
            .frame(maxWidth:.infinity,alignment:.leading).padding(14)
            .background(Palette.surface,in:RoundedRectangle(cornerRadius:18))
            .overlay(RoundedRectangle(cornerRadius:18).stroke(Palette.lavender,lineWidth:1))
        }
    }
    private func recapTile(value:String,label:String)->some View {
        VStack(spacing:2){
            Text(value).font(.system(size:14,weight:.bold)).foregroundColor(Palette.purple)
            Text(label).font(.system(size:9.5,weight:.medium)).foregroundColor(Palette.muted).lineLimit(1)
        }
        .frame(maxWidth:.infinity).padding(.vertical,7)
        .background(Palette.background,in:RoundedRectangle(cornerRadius:12))
    }
    private var throwbackCard:some View {
        VStack(alignment:.leading,spacing:4){
            Text(universe.throwbackLabel.uppercased()).font(.system(size:10,weight:.bold)).tracking(1.6).foregroundColor(Palette.purple)
            Text("“\(universe.throwbackText)”").font(.system(size:13)).foregroundColor(Palette.ink).lineLimit(3)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(14).background(Palette.blue,in:RoundedRectangle(cornerRadius:18)).overlay(RoundedRectangle(cornerRadius:18).stroke(Palette.purple.opacity(0.12),lineWidth:1))
    }
    private var chosenWidgetKinds:[Int] {
        chosenWidgets.split(separator:",").compactMap{Int($0)}.filter{(0..<WidgetPresentation.titles.count).contains($0)}
    }
    private var liveWidgetSnapshot:WidgetSnapshot {
        var v=WidgetBridge.makeSnapshot(from:universe)
        v.backgroundRevision=widgetStyleRevision
        v.saved=Date().timeIntervalSince1970
        return v
    }
    @ViewBuilder private var chosenWidgetsSection:some View {
        let kinds=chosenWidgetKinds
        let snapshot=liveWidgetSnapshot
        VStack(alignment:.leading,spacing:8){
            HStack{
                Text("OUR WIDGETS").font(.system(size:10,weight:.bold)).tracking(1.6).foregroundColor(Palette.purple)
                Spacer()
                Button{Touch.tap();widgetGallerySheet=true}label:{
                    Text(kinds.isEmpty ? "Choose widgets ↗" : "Customize (\(kinds.count)) ↗")
                        .font(.system(size:11.5,weight:.semibold))
                        .foregroundColor(Palette.purple)
                        .padding(.horizontal,11).padding(.vertical,5)
                        .background(Palette.lavender.opacity(0.75),in:Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home-customize-widgets")
            }
            .zIndex(10)
            ForEach(kinds,id:\.self){kind in
                UniverseWidgetCard(entry:UniverseEntry(date:Date(),value:snapshot),kind:kind,previewFamily:.systemMedium)
                    .id("home-widget-\(kind)-\(widgetStyleRevision)")
                    .frame(maxWidth:.infinity)
                    .frame(height:kind == 4 ? 184 : 168)
                    .clipShape(RoundedRectangle(cornerRadius:24,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:24,style:.continuous).stroke(Palette.purple.opacity(0.16),lineWidth:1))
                    .shadow(color:Palette.purple.opacity(0.10),radius:10,y:4)
                    .contentShape(RoundedRectangle(cornerRadius:24,style:.continuous))
                    .allowsHitTesting(false)
            }
        }
    }
    private var sinceCard:some View {
        Button{Touch.tap();open(BookRoute(personal:true,chapter:0))}label:{
            Group{
                if let since=universe.keepsakes["since"] as? [String:Any],let start=BookDates.instant(since["startedAt"] as? String ?? "") {
                    let days=max(0,Int(Date().timeIntervalSince(start)))/86400
                    let m=togetherMilestone(days:days)
                    HStack(alignment:.center,spacing:8){
                        VStack(alignment:.leading,spacing:3){
                            Text("Together ♡").font(.system(size:11.5,weight:.semibold)).foregroundColor(Palette.purple)
                            TimelineView(.periodic(from:.now,by:reduced || paused ? 60 : 1)){context in
                                let elapsed=max(0,Int(context.date.timeIntervalSince(start)))
                                let d=elapsed/86400
                                Text("\(d) days · "+String(format:"%02d:%02d:%02d",elapsed/3600%24,elapsed/60%60,elapsed%60))
                                    .font(.system(size:18,weight:.bold)).monospacedDigit().foregroundColor(Palette.ink)
                                    .lineLimit(1).minimumScaleFactor(0.85)
                            }
                            Text("Since "+BookDates.shortDisplay(start)+" · ET")
                                .font(.system(size:10)).foregroundColor(Palette.muted)
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        Spacer(minLength:6)
                        HStack(spacing:7){
                            ZStack{
                                Circle().stroke(Palette.purple.opacity(0.16),lineWidth:4)
                                Circle().trim(from:0,to:m.progress)
                                    .stroke(Palette.violet,style:StrokeStyle(lineWidth:4,lineCap:.round))
                                    .rotationEffect(.degrees(-90))
                                Text(m.label).font(.system(size:10,weight:.bold)).foregroundColor(Palette.ink)
                            }.frame(width:40,height:40)
                            VStack(alignment:.leading,spacing:2){
                                Text("Next milestone").font(.system(size:9,weight:.semibold)).foregroundColor(Palette.muted).lineLimit(1)
                                Text("in \(m.remaining) \(m.remaining==1 ? "day":"days")").font(.system(size:11.5,weight:.bold)).foregroundColor(Palette.violet).lineLimit(1)
                            }
                        }
                        .frame(minWidth:136,alignment:.center)
                        .padding(.horizontal,10).padding(.vertical,8)
                        .background(Color.white.opacity(0.82),in:RoundedRectangle(cornerRadius:16,style:.continuous))
                        .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).stroke(Palette.purple.opacity(0.10),lineWidth:1))
                    }
                } else {
                    Text("Set our beginning in Since us.").foregroundColor(Palette.muted)
                }
            }
            .frame(maxWidth:.infinity,minHeight:58,alignment:.leading)
            .padding(.horizontal,14).padding(.vertical,11)
            .background(Palette.blue,in:RoundedRectangle(cornerRadius:20,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:20,style:.continuous).stroke(Palette.purple.opacity(0.08),lineWidth:1))
        }.accessibilityLabel("Our time together. Open Since us")
    }
}
private struct HeartSummaryButton:View {
    @ObservedObject var counter:HeartTapCounter
    let from:String
    let partner:String
    let today:String
    let baseMyToday:Int
    let basePartnerToday:Int
    let baseTotal:Int
    let baseDays:Int
    let baseLives:Int
    let baseTodayComplete:Bool
    let openHistory:()->Void
    var body:some View {
        let bonusToday=counter.count(from:from,day:today)
        let myToday=baseMyToday+bonusToday
        let total=baseTotal+counter.totalBonus
        let streakDays=(!baseTodayComplete && bonusToday>0) ? (baseDays>0 ? baseDays+1:1) : baseDays
        let nextHeart=[1000,5000,10000,25000,40000,50000,75000,100000,250000,500000,1000000].first{$0>total} ?? (((total/100000)+1)*100000)
        let nextStreak=[7,14,30,50,100,150,200,365].first{$0>streakDays} ?? (streakDays+50)
        let hint="\(total.formatted()) ♡ · \((nextHeart-total).formatted()) to \(nextHeart/1000)k · \(max(0,nextStreak-streakDays))d to \(nextStreak)d"
        return Button{Touch.tap();openHistory()}label:{
            VStack(alignment:.center,spacing:4){
                HStack(spacing:8){
                    Text("You \(myToday)  ♡  \(partner) \(basePartnerToday)")
                        .font(.system(size:12.5,weight:.medium)).foregroundColor(Palette.ink)
                        .accessibilityLabel("Today · you \(myToday)  ♡  \(partner) \(basePartnerToday)")
                    Text("·").foregroundColor(Palette.muted.opacity(0.5))
                    Text("✦ \(streakDays) days · \(baseLives) \(baseLives==1 ? "life":"lives")")
                        .font(.system(size:12,weight:.semibold)).foregroundColor(Palette.purple)
                }
                .lineLimit(1).minimumScaleFactor(0.82)
                Text(hint).font(.system(size:10.5)).foregroundColor(Palette.muted)
            }
            .frame(maxWidth:.infinity,minHeight:36,alignment:.center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Our heart history")
        .accessibilityValue("Today · you \(myToday)  ♡  \(partner) \(basePartnerToday). Heart streak, \(streakDays) days, \(baseLives) lives")
        .accessibilityHint("Tap to see our daily hearts")
    }
}

private struct StreakShieldBannerView:View {
    @EnvironmentObject private var universe:UniverseStore
    @ObservedObject var counter:HeartTapCounter
    let from:String
    let partner:String
    let today:String
    let baseMyToday:Int
    let basePartnerToday:Int
    let baseDays:Int
    let baseTodayComplete:Bool
    private static let easternCalendar:Calendar = {
        var cal=Calendar(identifier:.gregorian);cal.timeZone=BookDates.eastern;return cal
    }()
    var body:some View {
        let bonusToday=counter.count(from:from,day:today)
        let myCount=baseMyToday+bonusToday
        let partnerCount=basePartnerToday
        let hour=Self.easternCalendar.component(.hour,from:Date())
        if hour >= 20 && (myCount == 0 || partnerCount == 0) {
            let streakDays=(!baseTodayComplete && bonusToday>0) ? (baseDays>0 ? baseDays+1:1) : baseDays
            HStack(spacing:8){
                Text(myCount == 0 && partnerCount == 0 ? "🛡️ Past 8 PM ET · Send 1 heart so our \(streakDays)-day streak stays glowing — or ping \(partner)!" : myCount == 0 ? "🛡️ Send 1 heart so \(partner) isn’t solo today (\(partnerCount) ♡ sent) ♡" : "🛡️ You sent \(myCount) ♡ today — tap to ping \(partner) so you aren’t solo tonight!")
                    .font(.system(size:11,weight:.semibold))
                    .foregroundColor(Color(red:92/255,green:67/255,blue:40/255))
                    .lineLimit(2)
                Spacer(minLength:4)
                if myCount == 0 {
                    Button{Touch.tap(true);do{try universe.sendHeart()}catch{universe.error=error.localizedDescription}}label:{
                        Text("Send ♡").font(.system(size:11,weight:.bold)).padding(.horizontal,10).padding(.vertical,5).background(Palette.purple,in:Capsule()).foregroundColor(.white)
                    }
                } else {
                    Button{Touch.tap(true);do{try universe.sendNudge("Don’t forget your daily heart for our \(streakDays)-day streak! 🛡️♡")}catch{universe.error=error.localizedDescription}}label:{
                        Text("💫 Nudge").font(.system(size:11,weight:.bold)).padding(.horizontal,10).padding(.vertical,5).background(Color.white,in:Capsule()).foregroundColor(Palette.purple)
                    }
                }
            }
            .padding(.horizontal,10).padding(.vertical,7)
            .background(Color(red:1,green:248/255,blue:237/255),in:RoundedRectangle(cornerRadius:14,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:14,style:.continuous).stroke(Color(red:237/255,green:217/255,blue:192/255),lineWidth:1))
        }
    }
}

struct HeartHistoryView:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    private var last7Days:[(day:String,me:Int,her:Int)] {
        var result:[(String,Int,Int)]=[]
        var cursor=HeartLedger.day()
        for _ in 0..<7 {
            let row=universe.heartDays[cursor]
            result.append((cursor,row?["me"] ?? 0,row?["asechka"] ?? 0))
            cursor=HeartLedger.previous(cursor)
        }
        return result.reversed()
    }
    var body:some View {NavigationStack{List{
        Section("Weekly heart recap"){
            let days=last7Days
            let maxCount=max(1,days.map{$0.me+$0.her}.max() ?? 1)
            let weekTotal=days.reduce(0){$0+$1.me+$1.her}
            Text("Last 7 days · \(weekTotal.formatted()) hearts together ♡").font(.subheadline.weight(.semibold)).foregroundColor(Palette.purple)
            HStack(alignment:.bottom,spacing:8){
                ForEach(days,id:\.day){d in
                    let sum=d.me+d.her
                    VStack(spacing:4){
                        Text(sum>0 ? "\(sum)":"").font(.system(size:9)).foregroundColor(Palette.muted)
                        RoundedRectangle(cornerRadius:5).fill(sum>0 ? Palette.purple:Palette.lavender).frame(height:max(6,CGFloat(sum)/CGFloat(maxCount)*64))
                        Text(String(d.day.suffix(2))).font(.system(size:10)).foregroundColor(Palette.muted)
                    }.frame(maxWidth:.infinity)
                }
            }.padding(.vertical,6)
        }
        Section{Text("Every heart counts. Days follow Eastern time.").font(.subheadline).foregroundColor(Palette.muted)
            let total=universe.heartDays.values.reduce((me:0,her:0)){($0.me+($1["me"] ?? 0),$0.her+($1["asechka"] ?? 0))}
            Text("All time · Youssef \(total.me.formatted()) ♡  ·  Asnat \(total.her.formatted()) ♡").font(.subheadline)
            let shared=universe.sharedHeartStreak()
            Text("Our shared streak · \(shared.days) days · \(shared.lives) \(shared.lives==1 ? "life":"lives")").foregroundColor(Palette.purple)
            Text("One heart from either of us keeps our day. A missed day uses a life; without one, we start again. Unused lives stack.").font(.subheadline).foregroundColor(Palette.muted)
            Text("Next life · \(shared.nextLifeOn) · one more every month on the 12th").font(.subheadline)
            ForEach(shared.protectedDays,id:\.self){day in Text("\(day) · protected with a life ♡").font(.subheadline).foregroundColor(Palette.purple)}
        }
        Section("Our days of little hearts"){
            if universe.heartDays.isEmpty{Text("Your first heart starts our story here.").foregroundColor(Palette.muted)}
            ForEach(universe.heartDays.keys.sorted(by:>),id:\.self){day in VStack(alignment:.leading,spacing:9){Text(BookDates.day(day).map{BookDates.display($0)} ?? day).font(.headline);HStack{Text("Youssef  \(universe.heartDays[day]?["me"] ?? 0) ♡");Spacer();Text("Asnat  \(universe.heartDays[day]?["asechka"] ?? 0) ♡")}.font(.subheadline).foregroundColor(Palette.purple)}.padding(.vertical,7)}
        }
    }.scrollContentBackground(.hidden).background(Palette.background).navigationTitle("Our heart history").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.confirmationAction){Button("Done"){dismiss()}}}}}
}

struct StatusNoteSheet:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    @Binding var draft:String
    private let presets=["In class til 4 📚","Studying right now ☕","Heading home soon 🚗","Free to call whenever 📞","About to sleep 🌙"]
    var body:some View {
        NavigationStack{
            VStack(alignment:.leading,spacing:16){
                Text("Leave a mini status line right under your mood on Home.").font(.subheadline).foregroundColor(Palette.muted)
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:6){
                        ForEach(presets,id:\.self){preset in
                            Button{Touch.tap();draft=preset}label:{
                                Text(preset).font(.system(size:12,weight:.medium)).padding(.horizontal,11).padding(.vertical,7).background(.white,in:Capsule()).overlay(Capsule().stroke(Palette.purple.opacity(0.16),lineWidth:1)).foregroundColor(Palette.ink)
                            }
                        }
                    }
                }
                TextField("e.g. In class til 4 📚 (up to 80 chars)",text:$draft)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of:draft){if $0.count>80{draft=String($0.prefix(80))}}
                HStack{
                    Button("Clear status"){
                        do{try universe.setStatusNote("");draft="";Touch.tap();dismiss()}catch{universe.error=error.localizedDescription}
                    }.foregroundColor(Palette.muted)
                    Spacer()
                    Button("Save status ♡"){
                        do{try universe.setStatusNote(draft);Touch.tap(true);dismiss()}catch{universe.error=error.localizedDescription}
                    }.padding(.horizontal,18).padding(.vertical,10).background(Palette.purple,in:Capsule()).foregroundColor(.white)
                }
                Spacer()
            }
            .padding(22)
            .background(Palette.background)
            .navigationTitle("Your mini status 💬")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.confirmationAction){Button("Done"){dismiss()}}}
        }
    }
}

struct PromptHistorySheet:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    @State private var customText = ""
    @State private var useToday = false
    var body:some View {
        let items = universe.dailyPrompt?.history ?? []
        let queue = universe.dailyPrompt?.customQueue ?? []
        return NavigationStack{
            ScrollView{
                LazyVStack(alignment:.leading,spacing:12){
                    VStack(alignment:.leading,spacing:10){
                        Text("Questions change at midnight Eastern. We keep up to 60 days of answers and 30 waiting questions.").font(.footnote).foregroundColor(Palette.muted)
                        Text("ASK A CUSTOM QUESTION").font(.system(size:10,weight:.bold)).tracking(1.5).foregroundColor(Palette.purple)
                        TextField("Write a question for both of us to answer…",text:$customText,axis:.vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)
                            .onChange(of:customText){if $0.count>240{customText=String($0.prefix(240))}}
                        Toggle("Use for today right now (if unanswered)",isOn:$useToday).font(.caption)
                        Button("Add custom question ♡"){
                            do{
                                try universe.addCustomPrompt(customText,forToday:useToday)
                                customText=""; useToday=false; Touch.tap(true)
                            }catch{universe.error=error.localizedDescription}
                        }.font(.subheadline.weight(.semibold)).frame(maxWidth:.infinity).padding(.vertical,10).background(Palette.purple,in:Capsule()).foregroundColor(.white).disabled(!(3...240).contains(customText.trimmingCharacters(in:.whitespacesAndNewlines).utf16.count))
                    }
                    .padding(14).frame(maxWidth:.infinity,alignment:.leading).background(Palette.surface,in:RoundedRectangle(cornerRadius:18)).overlay(RoundedRectangle(cornerRadius:18).stroke(Palette.lavender,lineWidth:1))
                    if !queue.isEmpty {
                        Text("UPCOMING CUSTOM QUESTIONS (\(queue.count))").font(.system(size:10,weight:.bold)).tracking(1.5).foregroundColor(Palette.purple).padding(.top,4)
                        ForEach(queue){q in
                            HStack(alignment:.top,spacing:8){
                                VStack(alignment:.leading,spacing:4){
                                    Text("Asked by \(Post.name(q.by))").font(.caption2.weight(.bold)).foregroundColor(Palette.purple)
                                    Text(q.text).font(.subheadline).foregroundColor(Palette.ink)
                                }
                                Spacer()
                                Button("Remove",role:.destructive){
                                    do{try universe.removeCustomPrompt(q.id);Touch.tap()}catch{universe.error=error.localizedDescription}
                                }.font(.caption)
                            }
                            .padding(12).frame(maxWidth:.infinity,alignment:.leading).background(Palette.surface,in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).stroke(Palette.lavender,lineWidth:1))
                        }
                    }
                    Text("PAST ANSWERS ARCHIVE").font(.system(size:10,weight:.bold)).tracking(1.5).foregroundColor(Palette.purple).padding(.top,4)
                    if items.isEmpty {
                        Text("As we answer daily questions together, our past answers will collect here. ♡").font(.subheadline).foregroundColor(Palette.muted).padding(.vertical,24)
                    } else {
                        ForEach(items){item in
                            VStack(alignment:.leading,spacing:8){
                                HStack{
                                    Text(item.day).font(.caption.weight(.bold)).foregroundColor(Palette.purple)
                                    Spacer()
                                    Text((item.asnat != nil && item.youssef != nil) ? "Both answered ♡" : "Saved").font(.caption2.weight(.semibold)).foregroundColor(Palette.purple)
                                }
                                Text(item.prompt).font(.system(size:15,weight:.semibold)).foregroundColor(Palette.ink)
                                if let a=item.asnat,!a.isEmpty, item.youssef != nil || universe.actor == "asnat" {
                                    Text("Asnat: \(a)").font(.system(size:13)).foregroundColor(Palette.ink)
                                }
                                if let y=item.youssef,!y.isEmpty, item.asnat != nil || universe.actor == "youssef" {
                                    Text("Youssef: \(y)").font(.system(size:13)).foregroundColor(Palette.ink)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth:.infinity,alignment:.leading)
                            .background(Palette.surface,in:RoundedRectangle(cornerRadius:18))
                            .overlay(RoundedRectangle(cornerRadius:18).stroke(Palette.lavender,lineWidth:1))
                        }
                    }
                }.padding(20)
            }
            .background(Palette.background)
            .navigationTitle("Question Archive ♡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.confirmationAction){Button("Done"){dismiss()}}}
        }
    }
}
