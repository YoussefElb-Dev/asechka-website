import SwiftUI
import UIKit
import UserNotifications
import WatchConnectivity
import WidgetKit

enum Palette {
    private static func dynamic(light:UIColor,dark:UIColor)->Color {
        Color(UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light })
    }
    static let ink=dynamic(light:UIColor(red:38/255,green:52/255,blue:81/255,alpha:1),dark:UIColor(red:244/255,green:242/255,blue:247/255,alpha:1))
    static let muted=dynamic(light:UIColor(red:100/255,green:112/255,blue:139/255,alpha:1),dark:UIColor(red:164/255,green:163/255,blue:173/255,alpha:1))
    static let purple=dynamic(light:UIColor(red:107/255,green:92/255,blue:181/255,alpha:1),dark:UIColor(red:185/255,green:168/255,blue:237/255,alpha:1))
    static let violet=dynamic(light:UIColor(red:108/255,green:92/255,blue:231/255,alpha:1),dark:UIColor(red:162/255,green:142/255,blue:242/255,alpha:1))
    static let background=dynamic(light:UIColor(red:247/255,green:249/255,blue:1,alpha:1),dark:UIColor(red:16/255,green:17/255,blue:18/255,alpha:1))
    static let surface=dynamic(light:UIColor.white,dark:UIColor(red:25/255,green:26/255,blue:30/255,alpha:1))
    static let border=dynamic(light:UIColor(red:238/255,green:235/255,blue:248/255,alpha:1),dark:UIColor(red:48/255,green:49/255,blue:55/255,alpha:1))
    static let lavender=dynamic(light:UIColor(red:238/255,green:235/255,blue:248/255,alpha:1),dark:UIColor(red:34/255,green:35/255,blue:41/255,alpha:1))
    static let blue=dynamic(light:UIColor(red:234/255,green:241/255,blue:252/255,alpha:1),dark:UIColor(red:30/255,green:32/255,blue:42/255,alpha:1))
    static let gradient=LinearGradient(colors:[lavender,blue],startPoint:.topLeading,endPoint:.bottomTrailing)
}
enum Touch {
    private static let soft=UIImpactFeedbackGenerator(style:.soft)
    private static let confirmation=UINotificationFeedbackGenerator()
    static func tap(_ success:Bool=false){
        guard UserDefaults.standard.object(forKey:"haptics") as? Bool != false else{return}
        if success{confirmation.notificationOccurred(.success);confirmation.prepare()}else{soft.impactOccurred();soft.prepare()}
    }
}
extension Notification.Name {
    static let scrollToTop=Notification.Name("asechka.scrollToTop")
}
struct SoftPress:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @AppStorage("motion-paused") private var motionPaused=false
    private var reduced:Bool { systemMotion || motionPaused }
    func makeBody(configuration:Configuration)->some View {
        configuration.label.contentShape(Rectangle()).scaleEffect(configuration.isPressed && !reduced ? 0.96:1)
            .opacity(configuration.isPressed ? 0.8:1)
            .animation(reduced ? nil:.spring(response:0.32,dampingFraction:0.65),value:configuration.isPressed)
    }
}
struct NavTabButtonStyle:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @AppStorage("motion-paused") private var motionPaused=false
    private var reduced:Bool { systemMotion || motionPaused }
    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.93:1)
            .opacity(configuration.isPressed ? 0.88:1)
            .animation(reduced ? nil:.spring(response:0.24,dampingFraction:0.72),value:configuration.isPressed)
    }
}
extension View {
    func card()->some View {self.padding(20).frame(maxWidth:.infinity,alignment:.leading).background(Palette.surface,in:RoundedRectangle(cornerRadius:24)).overlay(RoundedRectangle(cornerRadius:24).stroke(Palette.border,lineWidth:1)).shadow(color:Palette.purple.opacity(0.05),radius:10,x:0,y:4)}
    func primary()->some View {self.font(.system(size:15,weight:.semibold)).padding(.horizontal,20).frame(minHeight:48).foregroundColor(.white).background(Palette.purple,in:RoundedRectangle(cornerRadius:16))}
}
struct Avatar:View {
    var actor:String
    var size:CGFloat=38
    var body:some View {
        Text(actor=="asnat" ? "A":actor=="youssef" ? "Y":"♡")
            .font(.system(size:size*0.37,weight:.semibold)).foregroundColor(Palette.purple)
            .frame(width:size,height:size).background(Palette.gradient,in:Circle())
    }
}
final class ForegroundNotificationDelegate:NSObject,UNUserNotificationCenterDelegate {
    static let shared=ForegroundNotificationDelegate()
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping(UNNotificationPresentationOptions)->Void){
        completionHandler([.banner,.sound])
    }
}
@main struct AsechkaApp:App {
    @StateObject private var universe=UniverseStore()
    init(){
        UNUserNotificationCenter.current().delegate=ForegroundNotificationDelegate.shared
        WatchSession.activatePhone()
    }
    var body:some Scene {WindowGroup{RootView().autocorrectionDisabled(false).environmentObject(universe).tint(Palette.purple).preferredColorScheme(.light).buttonStyle(SoftPress())}}
}
struct ComposeRequest:Identifiable {let id=UUID();var photo:Bool;var post:Post?;var collection:PhotoCollection = .memories}
struct PostSelection:Identifiable {var post:Post;var id:String{post.key}}
struct RootView:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @AppStorage("motion-paused") private var motionPaused=false
    private var reduced:Bool { systemMotion || motionPaused }
    @State private var tab=0
    @State private var visitedTabs:Set<Int>=[0]
    @State private var composer:ComposeRequest?
    @State private var messages=false
    @State private var settings=false
    @State private var connection=false
    @Namespace private var tabMotion
    @State private var corner=false
    @State private var savedOnly=false
    @State private var photoSection:PhotoSection = .all
    @State private var memoryTab=0
    @State private var keyboardOpen=false
    @State private var dockWidth:CGFloat=0
    @State private var safeBottom:CGFloat = UIApplication.shared.connectedScenes.compactMap{$0 as? UIWindowScene}.flatMap{$0.windows}.first{$0.isKeyWindow}?.safeAreaInsets.bottom ?? 0
    private let baseTabs:[(String,String,String)]=[("house","house.fill","Home"),("photo.on.rectangle","photo.on.rectangle.fill","Memories"),("sparkles","sparkles","Our days"),("character.bubble","character.bubble.fill","Words"),("gamecontroller","gamecontroller.fill","Games")]
    private var tabs:[(String,String,String)]{
        guard memoryTab==2 else{return baseTabs}
        var list=baseTabs
        // Quotes reads as words, never as another gallery of pictures.
        list[1]=("text.quote","text.quote","Quotes")
        return list
    }
    var body:some View {
        Group {
            if universe.storageUnavailable {VStack(spacing:20){Image(systemName:"lock.shield").font(.largeTitle);Text("Your saved space is temporarily unavailable.").font(.title2);Text("Restart the app to try again.").foregroundColor(Palette.muted)}.multilineTextAlignment(.center).padding(32)}
            else if universe.actor.isEmpty {IdentityView()}
            else if !universe.unlocked {DoorView()}
            else {shell}
        }
        .font(.custom("DMSans-Regular",size:15)).foregroundColor(Palette.ink)
        .transaction { if reduced { $0.disablesAnimations = true; $0.animation = nil } }
        .background(Palette.background.ignoresSafeArea())
        .overlay{if universe.unlocked && universe.requiresCode{Palette.background.ignoresSafeArea().accessibilityHidden(true)}}
        .accessibilityHidden(universe.unlocked && universe.requiresCode)
        .background(AppDoorWindow().frame(width:0,height:0))
        .background(KeyboardDismissWindow().frame(width:0,height:0))
        .background(MessagePopupWindow().frame(width:0,height:0))
        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardWillShowNotification)){_ in keyboardOpen=true}
        .onReceive(NotificationCenter.default.publisher(for:UIResponder.keyboardWillHideNotification)){_ in keyboardOpen=false}
        .sheet(isPresented:$messages){MessageHub()}
        .onChange(of:phase){if $0 != .active{universe.requireCode(background:$0 == .background)}}
        .sheet(item:$composer){request in ComposerView(request:request)}
        .sheet(isPresented:$corner){CornerView()}
        .sheet(isPresented:$settings){SettingsView()}
        .sheet(isPresented:$connection){ConnectionView()}
        .onOpenURL{url in
            guard let code=GamesRoom.invitationCode(url) else{return}
            visitedTabs.insert(4)
            if reduced {tab=4} else {withAnimation(.spring(response:0.32,dampingFraction:0.78,blendDuration:0.1)){tab=4}}
            universe.games.openInvitation(code)
        }
        .onAppear{
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--preview-fixture") && ProcessInfo.processInfo.arguments.contains("--games-preview"){visitedTabs.insert(4);tab=4}
            #endif
        }
        .task(id:"\(universe.actor)|\(universe.unlocked)|\(universe.requiresCode)|\(universe.online)|\(phase == .active)"){
            universe.games.configure(universe,active:phase == .active)
            universe.liveLocation.configure(active:phase == .active)
            universe.configureLiveSocket(active:phase == .active)
        }
        .alert("A little moment",isPresented:Binding(get:{universe.error != nil},set:{if !$0{universe.error=nil}})) {
            Button("OK",role:.cancel){universe.error=nil}
        }message:{Text(universe.error ?? "")}
        .task(id:phase){
            guard phase == .active else{return}
            while !Task.isCancelled {
                if universe.unlocked && !universe.requiresCode{await universe.refreshSharedHearts()}
                do{try await Task.sleep(nanoseconds:universe.liveConnected && universe.pending.isEmpty ? 30_000_000_000 : 6_000_000_000)}catch{return}
            }
        }
        .task(id:phase){
            guard phase == .active else{await universe.finishHeartSaves();return}
            WidgetCenter.shared.reloadAllTimelines()
            if universe.unlocked && !universe.requiresCode {await universe.refresh()}
            while !Task.isCancelled {
                do{try await Task.sleep(nanoseconds:180_000_000_000)}catch{return}
                if universe.unlocked && !universe.requiresCode{await universe.refresh()}
            }
        }
    }
    private func dockBottomPadding(for safeBottom:CGFloat)->CGFloat {
        if safeBottom > 16 { return max(17, safeBottom - 14) }
        if safeBottom > 0 { return safeBottom + 4 }
        return 10
    }
    private func switchTab(_ target:Int){
        if target == tab {
            Touch.tap()
            NotificationCenter.default.post(name:.scrollToTop,object:target)
            return
        }
        Touch.tap()
        visitedTabs.insert(target)
        if reduced {tab=target}
        else {withAnimation(.spring(response:0.32,dampingFraction:0.78,blendDuration:0.1)){tab=target}}
    }
    private var topBar:some View {
        HStack(spacing:10){
            VStack(alignment:.leading,spacing:2){
                HStack(spacing:7){
                    Text("asechka.").font(.custom("Manrope-Bold",size:24)).foregroundColor(Palette.ink)
                    if tab > 0 {
                        Text(tabs[tab].2)
                            .font(.system(size:11,weight:.bold))
                            .foregroundColor(Palette.violet)
                            .padding(.horizontal,9).padding(.vertical,3)
                            .background(Palette.lavender,in:Capsule())
                            .transition(.opacity.combined(with:.scale(scale:0.88,anchor:.leading)))
                    }
                }.animation(reduced ? nil:.spring(response:0.28,dampingFraction:0.82),value:tab)
                Button{
                    Touch.tap(true)
                    connection=true
                }label:{
                    let isQueued = universe.visibleQueuedCount > 0
                    let dotColor = (!universe.online || isQueued) ? Color(red:224/255,green:139/255,blue:44/255) : Color(red:46/255,green:196/255,blue:126/255)
                    HStack(spacing:5){
                        Circle().fill(dotColor).frame(width:6,height:6)
                        Text(universe.message).font(.system(size:11,weight:.semibold)).foregroundColor((!universe.online || isQueued) ? Color(red:138/255,green:83/255,blue:17/255) : Palette.muted).lineLimit(1)
                    }
                    .padding(.horizontal,8).padding(.vertical,3)
                    .background(Color.white.opacity(0.85),in:Capsule())
                    .overlay(Capsule().stroke(Palette.purple.opacity(0.12),lineWidth:1))
                }.buttonStyle(.plain).frame(minHeight:44).contentShape(Rectangle())
                .accessibilityLabel("Connection and saved changes").accessibilityValue(universe.message)
            }
            Spacer(minLength:4)
            HStack(spacing:4){
                Button{Touch.tap();messages=true}label:{
                    Image(systemName:"envelope.fill")
                        .font(.system(size:16,weight:.semibold))
                        .foregroundColor(Palette.ink.opacity(0.82))
                        .frame(width:44,height:44)
                        .background(Color.white.opacity(0.9),in:Circle())
                        .overlay(Circle().stroke(Palette.purple.opacity(0.10),lineWidth:1))
                }.accessibilityLabel("Messages")
                Button{Touch.tap(true);Task{await universe.forceRefresh()}}label:{
                    Image(systemName:"arrow.clockwise")
                        .font(.system(size:15,weight:.semibold))
                        .foregroundColor(Palette.ink.opacity(0.82))
                        .frame(width:44,height:44)
                        .background(Color.white.opacity(0.9),in:Circle())
                        .overlay(Circle().stroke(Palette.purple.opacity(0.10),lineWidth:1))
                }.accessibilityLabel("Refresh and reconnect")
                Button{Touch.tap();settings=true}label:{
                    Avatar(actor:universe.actor,size:36).frame(width:44,height:44).contentShape(Rectangle())
                        .overlay(Circle().stroke(Color.white,lineWidth:2))
                        .shadow(color:Palette.purple.opacity(0.15),radius:4,x:0,y:2)
                }.accessibilityLabel("Profile and settings")
            }
            .padding(4)
            .background(.ultraThinMaterial,in:Capsule())
            .background(Color.white.opacity(0.65),in:Capsule())
            .overlay(Capsule().stroke(Palette.purple.opacity(0.12),lineWidth:1))
        }
        .padding(.horizontal,18).padding(.top,8).padding(.bottom,10)
    }
    private var tabContent:some View {
        ZStack{
            if visitedTabs.contains(0) {
                FeedView(mode:0,savedOnly:$savedOnly,photoSection:$photoSection,memoryTab:$memoryTab,create:{composer=ComposeRequest(photo:$0,collection:.memories)},corner:{corner=true},openJar:{messages=true},navigate:{switchTab($0)})
                    .opacity(tab==0 ? 1:0)
                    .allowsHitTesting(tab==0)
                    .accessibilityHidden(tab != 0)
                    .zIndex(tab==0 ? 1:0)
            }
            if visitedTabs.contains(1) {
                FeedView(mode:1,savedOnly:$savedOnly,photoSection:$photoSection,memoryTab:$memoryTab,create:{composer=ComposeRequest(photo:$0,collection:photoSection.defaultCollection)},corner:{corner=true},openJar:{messages=true},navigate:{switchTab($0)})
                    .opacity(tab==1 ? 1:0)
                    .allowsHitTesting(tab==1)
                    .accessibilityHidden(tab != 1)
                    .zIndex(tab==1 ? 1:0)
            }
            if visitedTabs.contains(2) {
                DaysView()
                    .opacity(tab==2 ? 1:0)
                    .allowsHitTesting(tab==2)
                    .accessibilityHidden(tab != 2)
                    .zIndex(tab==2 ? 1:0)
            }
            if visitedTabs.contains(3) {
                WordsView()
                    .opacity(tab==3 ? 1:0)
                    .allowsHitTesting(tab==3)
                    .accessibilityHidden(tab != 3)
                    .zIndex(tab==3 ? 1:0)
            }
            if visitedTabs.contains(4) {
                GamesView(store:universe.games)
                    .opacity(tab==4 ? 1:0)
                    .allowsHitTesting(tab==4)
                    .accessibilityHidden(tab != 4)
                    .zIndex(tab==4 ? 1:0)
            }
        }
        .animation(reduced ? nil:.easeOut(duration:0.16),value:tab)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private var floatingDock:some View {
        HStack(spacing:6){
            HStack(spacing:1){
                ForEach(0..<tabs.count,id:\.self){index in
                    let active = tab == index
                    Button{switchTab(index)}label:{
                        ZStack{
                            if active {
                                Capsule()
                                    .fill(Color.white.opacity(0.92))
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Palette.purple.opacity(0.18),lineWidth:1)
                                    )
                                    .shadow(color:Palette.purple.opacity(0.15),radius:6,x:0,y:2)
                                    .matchedGeometryEffect(id:"active-nav-pill",in:tabMotion)
                            }
                            HStack(spacing:6){
                                Image(systemName:active ? tabs[index].1 : tabs[index].0)
                                    .font(.system(size:17.5,weight:active ? .bold : .medium))
                                    .foregroundColor(active ? Palette.violet : Palette.ink.opacity(0.64))
                                    .scaleEffect(active ? 1.06 : 0.96)
                                    .frame(width:22,height:22)
                                if active && dockWidth >= 430 {
                                    Text(tabs[index].2)
                                        .font(.system(size:13,weight:.bold))
                                        .foregroundColor(Palette.violet)
                                        .lineLimit(1)
                                        .fixedSize(horizontal:true,vertical:false)
                                        .transition(.asymmetric(insertion:.opacity.combined(with:.scale(scale:0.86,anchor:.leading)),removal:.opacity))
                                }
                            }
                            .padding(.horizontal,active && dockWidth >= 430 ? 10 : 0)
                            .frame(maxWidth:active && dockWidth >= 430 ? nil : .infinity)
                            .frame(height:46)
                        }
                        .frame(maxWidth:active && dockWidth >= 430 ? nil : .infinity)
                        .frame(height:46)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(NavTabButtonStyle())
                    .accessibilityLabel(tabs[index].2)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .padding(7)
            .frame(maxWidth:.infinity)
            .animation(reduced ? nil:.spring(response:0.32,dampingFraction:0.78,blendDuration:0.1),value:tab)
            .background(
                ZStack{
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(LinearGradient(colors:[Palette.lavender.opacity(0.32),Palette.blue.opacity(0.26)],startPoint:.topLeading,endPoint:.bottomTrailing))
                }
            )
            .overlay(
                Capsule()
                    .strokeBorder(LinearGradient(colors:[Color.white.opacity(0.90),Palette.purple.opacity(0.20)],startPoint:.top,endPoint:.bottom),lineWidth:1.2)
            )
            .shadow(color:Palette.purple.opacity(0.16),radius:12,x:0,y:5)

            Button{
                Touch.tap()
                composer=ComposeRequest(photo:!(tab==1 && memoryTab==2),collection:tab==1 ? photoSection.defaultCollection:.memories)
            }label:{
                Image(systemName:"plus")
                    .font(.system(size:22,weight:.bold))
                    .foregroundColor(.white)
                    .frame(width:60,height:60)
                    .background(
                        LinearGradient(colors:[Palette.violet,Palette.purple],startPoint:.topLeading,endPoint:.bottomTrailing),
                        in:Circle()
                    )
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.55),lineWidth:1.4))
                    .shadow(color:Palette.violet.opacity(0.32),radius:12,x:0,y:5)
            }
            .buttonStyle(SoftPress())
            .accessibilityLabel("Create post")
        }
    }
    private var shell:some View {
        ZStack {
            GeometryReader { geo in
                Color.clear
                    .onAppear { safeBottom = geo.safeAreaInsets.bottom }
                    .onChange(of: geo.safeAreaInsets.bottom) { safeBottom = $0 }
            }
            ZStack(alignment:.bottom){
                VStack(spacing:0){
                    topBar
                    tabContent
                        .background(GeometryReader { geo in Color.clear.onChange(of:geo.size.width,initial:true) { _, width in dockWidth=width } })
                }
                if !keyboardOpen {
                    floatingDock
                        .padding(.horizontal,14)
                        .padding(.bottom,dockBottomPadding(for:safeBottom))
                }
            }
            .ignoresSafeArea(.container,edges:.bottom)
            if let toast=universe.toast {
                VStack {
                    Text(toast)
                        .font(.system(size:13,weight:.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal,16).padding(.vertical,10)
                        .background(Palette.ink.opacity(0.92),in:Capsule())
                        .shadow(color:Palette.purple.opacity(0.24),radius:12,x:0,y:4)
                        .padding(.top,62)
                    Spacer()
                }
                .transition(.move(edge:.top).combined(with:.opacity))
                .allowsHitTesting(false)
                .zIndex(50)
            }
        }
        .animation(reduced ? nil:.spring(response:0.32,dampingFraction:0.82),value:universe.toast)
    }
}
struct IdentityView:View {
    @EnvironmentObject private var universe:UniverseStore
    var body:some View {
        VStack(spacing:18){Spacer()
            Image(systemName:"sparkles").font(.system(size:36)).foregroundColor(Palette.purple).frame(width:62,height:62).background(Palette.lavender,in:RoundedRectangle(cornerRadius:22))
            Text("OUR LITTLE UNIVERSE").font(.system(size:11,weight:.bold)).tracking(2).foregroundColor(Palette.purple)
            Text("Our little us.").font(.custom("Manrope-Bold",size:34))
            Text("Two people. One little home.\nWho’s here today?").multilineTextAlignment(.center).foregroundColor(Palette.muted)
            ForEach(["asnat","youssef"],id:\.self){actor in
                Button{Touch.tap(true);universe.choose(actor)}label:{HStack(spacing:14){Avatar(actor:actor,size:52);VStack(alignment:.leading,spacing:4){Text(Post.name(actor)).font(.headline);Text(actor=="asnat" ? "Birthday · August 5 · our Asechka":"Birthday · January 25 · made with love").font(.caption).foregroundColor(Palette.muted)};Spacer();Image(systemName:"arrow.right").foregroundColor(Palette.purple)}.padding(18).background(.white,in:RoundedRectangle(cornerRadius:24)).overlay(RoundedRectangle(cornerRadius:24).stroke(Palette.lavender,lineWidth:1))}
            };Spacer();Text("Made with a whole lot of love. ♡").font(.caption).foregroundColor(Palette.muted)
        }.padding(28)
    }
}
