import SwiftUI
import UIKit
import PhotosUI
import WidgetKit

struct LittleMessage:Codable,Identifiable,Equatable {
    var id:String;var from:String;var to:String;var text:String?;var preview:String;var day:String;var createdAt:String;var closedAt:String?;var mode:String?;var pinned:Bool?;var pending:Bool?
    var isJar:Bool { mode == "jar" }
}
struct MessageHub:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    @State private var text=""
    @State private var keepInJar=true
    @State private var pinToHome=true
    @State private var history=false
    private var remaining:Int{max(0,3-universe.littleMessages.filter{$0.from==universe.actor && $0.day==HeartLedger.day()}.count)}
    var body:some View {
        NavigationStack{ScrollView{VStack(alignment:.leading,spacing:18){
            Label("Our Love Jar",systemImage:"heart.text.square").font(.custom("Manrope-Bold",size:27))
            Text("\(remaining) of 3 notes left today").font(.subheadline).foregroundColor(Palette.purple)
            Text("Leave a warm note for \(universe.partner). Keep it in our Love Jar & pin it on Home, or send a read-once secret.").foregroundColor(Palette.muted)
            Picker("Note style",selection:$keepInJar){
                Text("Love Jar (keep)").tag(true)
                Text("Read once").tag(false)
            }.pickerStyle(.segmented)
            if keepInJar {
                Toggle("Pin this note to Home",isOn:$pinToHome).font(.subheadline)
            }
            ScrollView(.horizontal,showsIndicators:false){
                HStack(spacing:6){
                    ForEach(["Thinking of you right now ♡","So proud of you always ✨","Miss you so much 🥺","Goodnight my love 🌙"],id:\.self){preset in
                        Button{Touch.tap();text=preset}label:{
                            Text(preset).font(.system(size:11,weight:.medium)).padding(.horizontal,10).padding(.vertical,6).background(Color.white,in:Capsule()).overlay(Capsule().stroke(Palette.purple.opacity(0.16),lineWidth:1)).foregroundColor(Palette.ink)
                        }
                    }
                }
            }
            TextEditor(text:$text).frame(minHeight:160).padding(12).scrollContentBackground(.hidden).background(.white,in:RoundedRectangle(cornerRadius:22)).overlay(RoundedRectangle(cornerRadius:22).stroke(Palette.lavender)).accessibilityLabel("Your little message")
                .onChange(of:text){if $0.count>1000{text=String($0.prefix(1000))};try? universe.vault.save("message-draft:"+universe.actor,text)}
            HStack{Text("\(text.count) / 1,000");Spacer();Text("Resets at midnight Eastern")}.font(.caption).foregroundColor(Palette.muted)
            Button{do{try universe.sendMessage(text,mode:keepInJar ? "jar":"once",pinned:keepInJar && pinToHome);text="";Touch.tap(true);dismiss()}catch{universe.error=error.localizedDescription}}label:{Label(universe.online ? (keepInJar ? "Drop in our Love Jar ♡":"Send read-once secret"):"Save to send when online",systemImage:"paperplane.fill").frame(maxWidth:.infinity).padding(17).background(Palette.purple,in:Capsule()).foregroundColor(.white)}.disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || remaining==0)
            VoiceNotesSection()
            NavigationLink{WidgetGallery()}label:{Label("Our home-screen widgets",systemImage:"square.grid.2x2").frame(maxWidth:.infinity).padding(16).background(Palette.blue,in:Capsule())}
            Button{history=true}label:{Label("Love Jar & note history",systemImage:"clock.arrow.circlepath").frame(maxWidth:.infinity).padding(16).background(Palette.lavender,in:Capsule())}
        }.padding(24)}.background(Palette.background).navigationTitle("Our Love Jar").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.confirmationAction){Button("Done"){dismiss()}.accessibilityIdentifier("message-composer-close")}}}
        .onAppear{text=universe.vault.value("message-draft:"+universe.actor,as:String.self) ?? ""}
        .sheet(isPresented:$history){MessageHistory()}
    }
}
struct MessageHistory:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    var body:some View {NavigationStack{ScrollView{LazyVStack(alignment:.leading,spacing:14){
        Text("Love Jar notes stay readable forever and can be pinned on Home. Read-once secrets keep only a short preview.").font(.subheadline).foregroundColor(Palette.muted)
        ForEach(universe.littleMessages.reversed()){message in VStack(alignment:.leading,spacing:9){
            HStack{
                Text((message.from==universe.actor ? "To \(Post.name(message.to))":"From \(Post.name(message.from))")+" · "+message.day).font(.caption).foregroundColor(Palette.purple)
                Spacer()
                if message.pinned==true {Text("Pinned ♡").font(.caption2.weight(.semibold)).padding(.horizontal,8).padding(.vertical,3).background(Palette.lavender,in:Capsule()).foregroundColor(Palette.purple)}
            }
            Text(message.isJar ? (message.text ?? message.preview) : message.preview).font(.body).textSelection(.enabled)
            HStack{
                Text(message.isJar ? (message.pending==true ? "Waiting to sync":"Kept in Love Jar ♡") : (message.closedAt==nil ? (message.pending==true ? "Waiting to sync":"Waiting to be received"):"Read once · kept in our hearts")).font(.caption).foregroundColor(Palette.muted)
                Spacer()
                if message.isJar {
                    Button(message.pinned==true ? "Unpin":"Pin to Home"){
                        do{try universe.pinMessage(message,pinned:!(message.pinned==true));Touch.tap()}catch{universe.error=error.localizedDescription}
                    }.font(.caption.weight(.semibold)).foregroundColor(Palette.purple)
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(18).background(.white,in:RoundedRectangle(cornerRadius:22))}
        if universe.littleMessages.isEmpty{Text("Our first Love Jar note is waiting to be written. ♡").padding(.vertical,30)}
    }.padding(22)}.background(Palette.background).navigationTitle("Love Jar & history").toolbar{Button("Done"){dismiss()}.accessibilityIdentifier("message-history-close")}}}
}
struct IncomingMessage:View {
    @EnvironmentObject private var universe:UniverseStore
    let message:LittleMessage
    var body:some View {ZStack{Color.black.opacity(0.24).ignoresSafeArea();VStack(spacing:18){Image(systemName:message.isJar ? "heart.text.square.fill":"envelope.open.fill").font(.system(size:36)).foregroundColor(Palette.purple);Text(message.isJar ? "A new Love Jar note":"A little message for you").font(.custom("Manrope-Bold",size:25));Text("From \(Post.name(message.from)) · "+(message.isJar ? "saved in our Love Jar":"just this once")).font(.subheadline).foregroundColor(Palette.muted);ScrollView{Text(message.text ?? "").font(.system(size:21)).lineSpacing(7).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,12)}.frame(maxHeight:320);Text(message.isJar ? "This note stays safe in our Love Jar and on Home.":"Closing keeps only a short note in history. The full message won’t open again.").font(.caption).foregroundColor(Palette.muted);Button{do{try universe.closeMessage(message);Touch.tap(true)}catch{universe.error=error.localizedDescription}}label:{Text(message.isJar ? "Keep in our Love Jar ♡":"Keep it in my heart ♡").fontWeight(.semibold).frame(maxWidth:.infinity).padding(17).background(Palette.purple,in:Capsule()).foregroundColor(.white)}}.padding(26).background(Palette.background,in:RoundedRectangle(cornerRadius:30)).padding(22).frame(maxWidth:500).shadow(color:.black.opacity(0.1),radius:30)}.tint(Palette.purple)}
}
/// Above sheets and editors, below the optional biometric privacy window.
struct MessagePopupWindow:UIViewRepresentable {
    @EnvironmentObject var universe:UniverseStore
    func makeCoordinator()->Coordinator{Coordinator(universe)}
    func makeUIView(context:Context)->UIView{UIView()}
    func updateUIView(_ view:UIView,context:Context){context.coordinator.update()}
    static func dismantleUIView(_ view:UIView,coordinator:Coordinator){coordinator.hide()}
    @MainActor final class Coordinator:NSObject {
        let universe:UniverseStore;var window:UIWindow?;var current="";weak var previous:UIWindow?
        init(_ universe:UniverseStore){self.universe=universe;super.init();NotificationCenter.default.addObserver(self,selector:#selector(update),name:UIApplication.didBecomeActiveNotification,object:nil);NotificationCenter.default.addObserver(self,selector:#selector(hide),name:UIApplication.willResignActiveNotification,object:nil)}
        deinit{NotificationCenter.default.removeObserver(self)}
        @objc func update(){guard universe.unlocked,!universe.requiresCode,UIApplication.shared.applicationState == .active,let message=universe.incomingMessage else{hide();return};guard current != message.id else{return};hide();guard let scene=UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene}).first else{return};previous=scene.windows.first{$0.isKeyWindow};let w=UIWindow(windowScene:scene);w.windowLevel=UIWindow.Level(rawValue:UIWindow.Level.alert.rawValue+1);w.backgroundColor = .clear;w.rootViewController=UIHostingController(rootView:IncomingMessage(message:message).environmentObject(universe).preferredColorScheme(.light));w.rootViewController?.view.backgroundColor = .clear;w.rootViewController?.view.accessibilityViewIsModal=true;previous?.accessibilityElementsHidden=true;window=w;current=message.id;w.makeKeyAndVisible()}
        @objc func hide(){guard let w=window else{return};w.isHidden=true;window=nil;current="";previous?.accessibilityElementsHidden=false;previous?.makeKey();previous=nil}
    }
}

private struct WidgetPhotoEditorTarget: Identifiable {
    let id = UUID()
    let kind: Int? // nil = all widgets
}

struct WidgetPhotoEditorSheet: View {
    let targetKind: Int?
    let snapshot: WidgetSnapshot
    @Binding var bgDim: Double
    var onSaved: (String?) -> Void
    @EnvironmentObject private var universe: UniverseStore
    @Environment(\.dismiss) private var dismiss
    @State private var frame: WidgetPhotoFrame
    @State private var dragStart: CGPoint? = nil
    @State private var pinchStartScale: Double? = nil
    @State private var previewSize = 1
    @State private var saving = false

    init(targetKind: Int?, snapshot: WidgetSnapshot, bgDim: Binding<Double>, onSaved: @escaping (String?) -> Void) {
        self.targetKind = targetKind
        self.snapshot = snapshot
        self._bgDim = bgDim
        self.onSaved = onSaved
        self._frame = State(initialValue: WidgetSnapshot.exactPhotoFrame(for: targetKind))
    }

    private var previewKind: Int { targetKind ?? 4 }
    private var previewFamily: WidgetFamily { previewSize == 0 ? .systemSmall : (previewSize == 2 ? .systemLarge : .systemMedium) }
    private var previewPhoto: UIImage? { WidgetSnapshot.loadExactBackgroundData(for: targetKind).flatMap { UIImage(data: $0) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Drag directly on the widget to move the photo, pinch or use the sliders to zoom and frame it perfectly.")
                        .font(.subheadline)
                        .foregroundColor(Palette.muted)

                    Picker("Preview size", selection: $previewSize) {
                        Text("Small").tag(0)
                        Text("Medium").tag(1)
                        Text("Large").tag(2)
                    }.pickerStyle(.segmented)

                    // Live interactive widget preview with drag & pinch
                    let previewW: CGFloat? = previewSize == 0 ? 174 : nil
                    let previewH: CGFloat = previewSize == 0 ? 174 : (previewSize == 2 ? 320 : 178)
                    HStack {
                        if previewSize == 0 { Spacer(minLength: 0) }
                        UniverseWidgetCard(
                            entry: UniverseEntry(date: Date(), value: snapshot),
                            kind: previewKind,
                            previewFamily: previewFamily,
                            photoOverride: previewPhoto,
                            frameOverride: frame,
                            dimOverride: bgDim
                        )
                        .frame(maxWidth: previewW == nil ? .infinity : nil)
                        .frame(width: previewW, height: previewH)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Palette.purple.opacity(0.45), lineWidth: 2))
                        .shadow(color: Palette.purple.opacity(0.14), radius: 12, y: 5)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let start = dragStart ?? CGPoint(x: frame.offsetX, y: frame.offsetY)
                                    if dragStart == nil { dragStart = start }
                                    let dx = Double(value.translation.width) / 110.0
                                    let dy = Double(value.translation.height) / 110.0
                                    frame.offsetX = min(1.0, max(-1.0, start.x + dx))
                                    frame.offsetY = min(1.0, max(-1.0, start.y + dy))
                                }
                                .onEnded { _ in dragStart = nil }
                        )
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    let base = pinchStartScale ?? frame.scale
                                    if pinchStartScale == nil { pinchStartScale = base }
                                    frame.scale = min(3.0, max(1.0, base * Double(value)))
                                }
                                .onEnded { _ in pinchStartScale = nil }
                        )
                        if previewSize == 0 { Spacer(minLength: 0) }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("ZOOM").font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundColor(Palette.purple)
                                Spacer()
                                Text(String(format: "%.2fx", frame.scale)).font(.caption.monospacedDigit()).foregroundColor(Palette.muted)
                            }
                            Slider(value: $frame.scale, in: 1.0...3.0, step: 0.02).tint(Palette.purple)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("HORIZONTAL POSITION").font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundColor(Palette.purple)
                                Spacer()
                                Text("\(Int(frame.offsetX * 100))%").font(.caption.monospacedDigit()).foregroundColor(Palette.muted)
                            }
                            Slider(value: $frame.offsetX, in: -1.0...1.0, step: 0.02).tint(Palette.purple)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("VERTICAL POSITION").font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundColor(Palette.purple)
                                Spacer()
                                Text("\(Int(frame.offsetY * 100))%").font(.caption.monospacedDigit()).foregroundColor(Palette.muted)
                            }
                            Slider(value: $frame.offsetY, in: -1.0...1.0, step: 0.02).tint(Palette.purple)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("PHOTO OVERLAY TINT").font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundColor(Palette.purple)
                            HStack(spacing: 6) {
                                ForEach([(0.16, "Vivid"), (0.32, "Balanced"), (0.52, "Deep")], id: \.0) { option in
                                    let active = abs(bgDim - option.0) < 0.06
                                    Button {
                                        bgDim = option.0
                                        Touch.tap()
                                    } label: {
                                        Text(option.1)
                                            .font(.system(size: 12, weight: .semibold))
                                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                                            .background(active ? Palette.purple : Palette.background, in: Capsule())
                                            .foregroundColor(active ? .white : Palette.ink)
                                    }
                                }
                            }
                        }
                        HStack(spacing: 10) {
                            Button {
                                frame = WidgetPhotoFrame()
                                Touch.tap()
                            } label: {
                                Label("Center & Reset", systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                                    .background(Palette.lavender, in: Capsule())
                                    .foregroundColor(Palette.purple)
                            }
                            Button {
                                guard !saving else { return }
                                saving = true
                                Task {
                                    let err = await WidgetBridge.setBackgroundFrame(frame, dim: bgDim, for: targetKind, store: universe)
                                    saving = false
                                    onSaved(err)
                                    Touch.tap(true)
                                    dismiss()
                                }
                            } label: {
                                Text(saving ? "Syncing…" : "Save framing ♡")
                                    .font(.system(size: 13, weight: .bold))
                                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                                    .background(Palette.purple, in: Capsule())
                                    .foregroundColor(.white)
                            }
                            .disabled(saving)
                        }
                    }.card()
                }.padding(20)
            }
            .background(Palette.background)
            .navigationTitle(targetKind == nil ? "Resize & Position" : WidgetPresentation.titles[targetKind!])
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

struct WidgetGallery:View {
    var showCloseButton:Bool = false
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chosen-home-widgets") private var chosenWidgets="4"
    @State private var refreshingWidgets=false
    @State private var previewSize=1 // 0: Small, 1: Medium, 2: Large
    @State private var bgRevision=WidgetSnapshot.loadStyleConfig().revision
    @State private var bgDim=WidgetSnapshot.loadStyleConfig().dim
    @State private var allPhotoItem:PhotosPickerItem?
    @State private var singlePhotoItem:PhotosPickerItem?
    @State private var singlePhotoTarget:Int?=nil
    @State private var photoEditor:WidgetPhotoEditorTarget?=nil
    @State private var busyPhoto=false
    @State private var photoStatus:String?=nil

    private var chosenSet:Set<Int> {
        Set(chosenWidgets.split(separator:",").compactMap{Int($0)})
    }
    private var previewFamily:WidgetFamily {
        previewSize == 0 ? .systemSmall : (previewSize == 2 ? .systemLarge : .systemMedium)
    }
    private var hasAnyBackground:Bool {
        WidgetSnapshot.hasCustomBackground(for:nil) || (0..<WidgetPresentation.titles.count).contains{WidgetSnapshot.hasCustomBackground(for:$0)}
    }
    private func widgetSubtitle(_ kind:Int) -> String? {
        switch kind {
        case 4: return "All time milestones + \(universe.partner)’s mood"
        case 6: return "Shows \(universe.partner)’s Missing you / Sending a kiss status"
        case 7: return "Your pinned Love Jar note right on Home"
        case 8: return "Your shared Song of the Moment on repeat"
        case 9: return "Next monthiversary, anniversary & day milestone"
        default: return nil
        }
    }
    private func toggleWidget(_ kind:Int) {
        var set=chosenSet
        if set.contains(kind) { set.remove(kind) } else { set.insert(kind) }
        chosenWidgets=set.sorted().map(String.init).joined(separator:",")
        Touch.tap(true)
    }
    private func applyPickedPhoto(_ item:PhotosPickerItem, target:Int?) {
        busyPhoto=true
        photoStatus=nil
        Task {
            defer { busyPhoto=false }
            do {
                guard let raw = try await item.loadTransferable(type:Data.self), raw.count <= 25_000_000 else {
                    photoStatus="Choose a picture smaller than 25 MB."
                    return
                }
                let prepared = try await Task.detached(priority:.userInitiated) { try WidgetBridge.prepareBackgroundPhoto(raw) }.value
                photoStatus = "Saving photo…"
                let syncErr = await WidgetBridge.setBackgroundImage(prepared, for:target, store:universe)
                bgRevision = WidgetSnapshot.loadStyleConfig().revision
                if let issue = WidgetBridge.setupIssue {
                    photoStatus = issue
                } else if let syncErr {
                    photoStatus = "Saved locally. Widget sync needs a retry. " + syncErr
                } else {
                    photoStatus = target == nil ? "Shared photo saved. Widget refresh requested." : "Custom photo saved for “\(WidgetPresentation.titles[target!])” ♡"
                }
                Touch.tap(true)
                photoEditor = WidgetPhotoEditorTarget(kind: target)
            } catch {
                photoStatus=error.localizedDescription
            }
        }
    }
    private func updateDim(_ value:Double) {
        bgDim=value
        Touch.tap()
        Task {
            let err = await WidgetBridge.setBackgroundDim(value, store:universe)
            bgRevision = WidgetSnapshot.loadStyleConfig().revision
            if let err { photoStatus = "Tint saved in app, sync error: \(err)" }
        }
    }
    private var backgroundStudioCard:some View {
        let hasAllBg = WidgetSnapshot.hasCustomBackground(for:nil)
        return VStack(alignment:.leading,spacing:12){
            HStack(spacing:10){
                if let data = WidgetSnapshot.loadExactBackgroundData(for:nil), let img = UIImage(data:data) {
                    Image(uiImage:img)
                        .resizable().scaledToFill()
                        .frame(width:48,height:48)
                        .clipShape(RoundedRectangle(cornerRadius:14,style:.continuous))
                        .overlay(RoundedRectangle(cornerRadius:14,style:.continuous).stroke(Palette.purple.opacity(0.25),lineWidth:1))
                } else {
                    Image(systemName:"photo.on.rectangle.angled")
                        .font(.system(size:20,weight:.semibold))
                        .foregroundColor(Palette.purple)
                        .frame(width:48,height:48)
                        .background(Palette.lavender,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                }
                VStack(alignment:.leading,spacing:2){
                    Text("WIDGET BACKGROUND STUDIO").font(.system(size:10,weight:.bold)).tracking(1.6).foregroundColor(Palette.purple)
                    Text(hasAllBg ? "Shared photo selected" : "Add, resize & position a photo")
                        .font(.subheadline.weight(.semibold)).foregroundColor(Palette.ink)
                    Text("Individual photos below take priority. Clear a widget’s custom photo to use this one.")
                        .font(.caption).foregroundColor(Palette.muted)
                }
            }
            HStack(spacing:8){
                PhotosPicker(selection:$allPhotoItem,matching:.images,photoLibrary:.shared()){
                    Label(busyPhoto ? "Preparing…" : (hasAllBg ? "Change photo" : "Choose photo"),systemImage:"photo.badge.plus")
                        .font(.system(size:12.5,weight:.semibold))
                        .frame(maxWidth:.infinity).padding(.vertical,11)
                        .background(Palette.purple,in:Capsule())
                        .foregroundColor(.white)
                }
                .disabled(busyPhoto)
                .accessibilityIdentifier("widget-bg-pick-all")
                if hasAllBg {
                    Button{
                        photoEditor = WidgetPhotoEditorTarget(kind: nil)
                        Touch.tap()
                    }label:{
                        Label("Resize",systemImage:"crop")
                            .font(.system(size:12.5,weight:.semibold))
                            .padding(.horizontal,13).padding(.vertical,11)
                            .background(Palette.lavender,in:Capsule())
                            .foregroundColor(Palette.purple)
                    }
                    .accessibilityIdentifier("widget-bg-position-all")
                    Button(role:.destructive){
                        Touch.tap()
                        Task {
                            let err = await WidgetBridge.setBackgroundImage(nil, for:nil, store:universe)
                            bgRevision = WidgetSnapshot.loadStyleConfig().revision
                            photoStatus = err == nil ? "Restored signature gradient backdrop ♡" : "Cleared locally, sync error: \(err!)"
                        }
                    }label:{
                        Image(systemName:"trash")
                            .font(.system(size:13,weight:.semibold))
                            .padding(.horizontal,12).padding(.vertical,11)
                            .background(Palette.background,in:Capsule())
                            .foregroundColor(Palette.muted)
                    }
                    .accessibilityIdentifier("widget-bg-clear-all")
                }
            }
            if hasAnyBackground {
                VStack(alignment:.leading,spacing:6){
                    Text("PHOTO OVERLAY TINT").font(.system(size:9.5,weight:.bold)).tracking(1.4).foregroundColor(Palette.muted)
                    HStack(spacing:6){
                        ForEach([(0.16,"Vivid"),(0.32,"Balanced"),(0.52,"Deep")],id:\.0){option in
                            let active = abs(bgDim - option.0) < 0.06
                            Button{updateDim(option.0)}label:{
                                Text(option.1)
                                    .font(.system(size:12,weight:.semibold))
                                    .frame(maxWidth:.infinity).padding(.vertical,7)
                                    .background(active ? Palette.purple : Palette.background,in:Capsule())
                                    .foregroundColor(active ? .white : Palette.ink)
                            }
                        }
                    }
                }
            }
            if let photoStatus {
                Text(photoStatus).font(.caption.weight(.medium)).foregroundColor(Palette.purple)
            }
        }.card()
    }
    var body:some View {ScrollView{VStack(alignment:.leading,spacing:16){
        Text("Tap any widget below to pin it right onto your Asechka Home screen, or add it to your iPhone Home Screen via Edit → Add Widget → Asechka. Widgets automatically show \(universe.partner)’s mood — long-press any Home Screen widget → Edit Widget → Signed in as to lock it to Asnat or Youssef.").font(.subheadline).foregroundColor(Palette.muted)
        backgroundStudioCard
        VStack(alignment:.leading,spacing:10){
            Label(WidgetBridge.extensionPresent ? "Widget extension included":"Widget extension missing",systemImage:WidgetBridge.extensionPresent ? "checkmark.circle":"exclamationmark.circle").font(.subheadline.weight(.semibold)).accessibilityIdentifier("widget-extension-status")
            if !WidgetBridge.extensionPresent{Text("In Sideloadly, leave Remove App Extensions (Plug-ins) unchecked, then reinstall this IPA using the same Apple ID.").font(.caption)}
            Label(WidgetBridge.sharedDataAvailable ? "Shared widget storage available" : "App Group unavailable",
                  systemImage:WidgetBridge.sharedDataAvailable ? "checkmark.circle" : "exclamationmark.triangle")
                .font(.subheadline).accessibilityIdentifier("widget-data-status")
            if let issue = WidgetBridge.setupIssue {
                Text(issue).font(.caption).foregroundColor(Palette.muted)
            } else if WidgetSnapshot.didReadSnapshot {
                Label("Home Screen widget read shared data", systemImage: "checkmark.circle")
                    .font(.caption).foregroundColor(Palette.purple)
            } else {
                Text("Waiting for a Home Screen widget to read shared data. Add one, then reopen this page to check.")
                    .font(.caption).foregroundColor(Palette.muted)
            }
            Button {
                Touch.tap()
                refreshingWidgets = true
                Task {
                    defer { refreshingWidgets = false }
                    if let issue = WidgetBridge.refreshBackgrounds(universe) {
                        photoStatus = issue
                        return
                    }
                    photoStatus = "Widget refresh requested."
                    let err = await WidgetBridge.syncAllLocalStylesToServer(store: universe, force: true)
                    bgRevision = WidgetSnapshot.loadStyleConfig().revision
                    if let err { photoStatus = "Saved locally. " + err }
                }
            } label: {
                Label(refreshingWidgets ? "Refreshing…" : "Refresh & sync widgets", systemImage:"arrow.clockwise")
                    .frame(minHeight:44)
            }
            .disabled(refreshingWidgets || busyPhoto)
            .accessibilityIdentifier("refresh-widgets")
            Picker("Preview size",selection:$previewSize){
                Text("Small").tag(0)
                Text("Medium").tag(1)
                Text("Large").tag(2)
            }.pickerStyle(.segmented)
        }.card()
        let currentSnapshot = snapshot
        ForEach(0..<WidgetPresentation.titles.count,id:\.self){kind in
            let selected=chosenSet.contains(kind)
            let hasOwnBg=WidgetSnapshot.hasCustomBackground(for:kind)
            VStack(alignment:.leading,spacing:8){
                HStack(spacing:6){
                    VStack(alignment:.leading,spacing:1){
                        Text(WidgetPresentation.titles[kind]).font(.system(size:13,weight:.bold)).foregroundColor(Palette.ink)
                        if WidgetSnapshot.didReadPhoto(kind: kind, revision: bgRevision) {
                            Label("Photo read by widget", systemImage: "checkmark.circle")
                                .font(.caption2).foregroundColor(Palette.purple)
                        }
                        if let sub = widgetSubtitle(kind) {
                            Text(sub).font(.system(size:10.5,weight:.medium)).foregroundColor(Palette.purple)
                        }
                    }
                    Spacer(minLength:4)
                    PhotosPicker(selection:Binding(get:{singlePhotoTarget == kind ? singlePhotoItem : nil},set:{singlePhotoTarget=kind;singlePhotoItem=$0}),matching:.images,photoLibrary:.shared()){
                        Image(systemName:hasOwnBg ? "photo.fill" : "photo.badge.plus")
                            .font(.system(size:11.5,weight:.semibold))
                            .padding(.horizontal,9).padding(.vertical,5)
                            .background(hasOwnBg ? Palette.lavender : Color.white,in:Capsule())
                            .overlay(Capsule().stroke(Palette.purple.opacity(0.22),lineWidth:1))
                            .foregroundColor(Palette.purple)
                    }
                    .disabled(busyPhoto)
                    .accessibilityLabel("Set background photo for \(WidgetPresentation.titles[kind])")
                    if hasOwnBg {
                        Button{
                            photoEditor = WidgetPhotoEditorTarget(kind: kind)
                            Touch.tap()
                        }label:{
                            Image(systemName:"crop")
                                .font(.system(size:11.5,weight:.semibold))
                                .padding(.horizontal,8).padding(.vertical,5)
                                .background(Color.white,in:Capsule())
                                .overlay(Capsule().stroke(Palette.purple.opacity(0.22),lineWidth:1))
                                .foregroundColor(Palette.purple)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Resize and position photo for \(WidgetPresentation.titles[kind])")
                        Button{
                            Touch.tap()
                            Task {
                                let err = await WidgetBridge.setBackgroundImage(nil, for:kind, store:universe)
                                bgRevision = WidgetSnapshot.loadStyleConfig().revision
                                if let err { photoStatus = "Cleared locally, sync error: \(err)" }
                            }
                        }label:{
                            Image(systemName:"xmark.circle.fill")
                                .font(.system(size:14))
                                .foregroundColor(Palette.muted)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear custom photo for \(WidgetPresentation.titles[kind])")
                    }
                    Button{toggleWidget(kind)}label:{
                        Label(selected ? "On Home":"Pin",systemImage:selected ? "checkmark.circle.fill":"plus.circle")
                            .font(.system(size:11.5,weight:.semibold))
                            .padding(.horizontal,9).padding(.vertical,5)
                            .background(selected ? Palette.purple : Color.white,in:Capsule())
                            .foregroundColor(selected ? .white : Palette.purple)
                    }
                    .buttonStyle(.plain)
                }
                .zIndex(10)
                Button{toggleWidget(kind)}label:{
                    let previewWidth:CGFloat? = previewSize == 0 ? 168 : nil
                    let previewHeight:CGFloat = previewSize == 0 ? 168 : (previewSize == 2 ? 336 : (kind == 4 || kind == 9 ? 174 : 164))
                    HStack{
                        if previewSize == 0 { Spacer(minLength:0) }
                        UniverseWidgetCard(entry:UniverseEntry(date:Date(),value:currentSnapshot),kind:kind,previewFamily:previewFamily)
                            .id("widget-\(kind)-\(bgRevision)-\(previewSize)")
                            .frame(maxWidth:previewWidth == nil ? .infinity : nil)
                            .frame(width:previewWidth,height:previewHeight)
                            .clipShape(RoundedRectangle(cornerRadius:24,style:.continuous))
                            .allowsHitTesting(false)
                            .overlay(RoundedRectangle(cornerRadius:24,style:.continuous).stroke(selected ? Palette.purple : Palette.purple.opacity(0.14),lineWidth:selected ? 2 : 1))
                            .shadow(color:Palette.purple.opacity(0.10),radius:10,y:4)
                        if previewSize == 0 { Spacer(minLength:0) }
                    }
                    .contentShape(RoundedRectangle(cornerRadius:24,style:.continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("widget-preview-\(kind)")
            }
        }
        Text("Saved content works offline and syncs live from our edge server. The together timer runs live.").font(.caption).foregroundColor(Palette.muted)
    }.padding(22)}.background(Palette.background).navigationTitle("Our widgets").toolbar{if showCloseButton{ToolbarItem(placement:.confirmationAction){Button("Done"){dismiss()}.accessibilityIdentifier("widget-gallery-close")}}}.task{
        WidgetBridge.refresh(universe)
        let err = await WidgetBridge.syncAllLocalStylesToServer(store: universe, force: false)
        bgRevision = WidgetSnapshot.loadStyleConfig().revision
        if let err { photoStatus = "Widget sync needs retry: \(err)" }
    }
    .sheet(item:$photoEditor){target in
        WidgetPhotoEditorSheet(targetKind:target.kind,snapshot:snapshot,bgDim:$bgDim){ err in
            bgRevision = WidgetSnapshot.loadStyleConfig().revision
            photoStatus = WidgetBridge.setupIssue ?? err.map { "Framing saved locally. " + $0 } ?? "Framing saved. Widget refresh requested."
        }
    }
    .onChange(of:allPhotoItem){newItem in
        guard let picked = newItem else { return }
        allPhotoItem = nil
        applyPickedPhoto(picked, target:nil)
    }
    .onChange(of:singlePhotoItem){newItem in
        guard let picked = newItem, let target = singlePhotoTarget else { return }
        singlePhotoItem = nil
        applyPickedPhoto(picked, target:target)
    }}
    private var snapshot:WidgetSnapshot {
        var v = WidgetBridge.makeSnapshot(from:universe)
        v.backgroundDim = bgDim
        v.backgroundRevision = bgRevision
        v.saved = Date().timeIntervalSince1970
        return v
    }
}
