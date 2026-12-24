import SwiftUI
import UIKit
import PhotosUI
import ImageIO

struct PostDraft:Codable {
    var text=""
    var note=""
    var date=Date()
    var photo:Data?
    var collection:PhotoCollection?
    var photoType:Bool?
}
struct ComposerView:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var segmentMotion
    var request:ComposeRequest
    @State private var draft=PostDraft()
    @State private var photo=true
    @State private var selection:PhotosPickerItem?
    @State private var photoTask:Task<Void,Never>?
    @State private var preparing=false
    @State private var committed=false
    @State private var restored=false
    @State private var hadRestoredDraft=false
    @State private var confirmCancel=false
    @State private var failure:String?
    private var draftKey: String {
        let kind = request.photo ? (request.collection == .photography ? "photo:photography" : "photo") : "quote"
        return "post-draft:\(universe.actor):\(request.post?.id ?? kind)"
    }
    private var hasUnsavedContent:Bool {
        guard request.post == nil else { return false }
        return draft.photo != nil
            || !draft.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
            || !draft.note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }
    private var collectionBinding:Binding<PhotoCollection>{Binding(get:{draft.collection ?? request.post?.photoCollection ?? request.collection},set:{draft.collection=$0;persist()})}
    private var authorCard:some View {
        HStack(spacing:12){
            Avatar(actor:universe.actor,size:42)
            VStack(alignment:.leading,spacing:2){
                Text(universe.name).font(.system(size:15,weight:.bold)).foregroundColor(Palette.ink)
                Text("Our little universe · private to us").font(.system(size:12)).foregroundColor(Palette.muted)
            }
            Spacer()
            Text(photo ? "Photo" : "Quote")
                .font(.system(size:11,weight:.bold))
                .foregroundColor(Palette.violet)
                .padding(.horizontal,11).padding(.vertical,5)
                .background(Palette.lavender,in:Capsule())
        }
        .padding(14)
        .background(.white,in:RoundedRectangle(cornerRadius:20,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:20,style:.continuous).stroke(Palette.lavender,lineWidth:1))
    }
    private var draftRestoredBanner:some View {
        HStack(spacing:10){
            Image(systemName:"doc.text.fill")
                .font(.system(size:12,weight:.semibold))
                .foregroundColor(Palette.purple)
            Text("Saved draft restored")
                .font(.system(size:12,weight:.medium))
                .foregroundColor(Palette.ink)
            Spacer()
            Button("Start fresh"){
                Touch.tap()
                resetDraft()
            }
            .font(.system(size:12,weight:.semibold))
            .foregroundColor(Palette.violet)
            .padding(.horizontal,11).padding(.vertical,5)
            .background(.white,in:Capsule())
            .overlay(Capsule().stroke(Palette.purple.opacity(0.18),lineWidth:1))
            .accessibilityIdentifier("composer.draft.clear")
        }
        .padding(.horizontal,13).padding(.vertical,9)
        .background(Palette.lavender.opacity(0.75),in:RoundedRectangle(cornerRadius:16,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).stroke(Palette.purple.opacity(0.12),lineWidth:1))
    }
    private var typeSwitcher:some View {
        HStack(spacing:4){
            ForEach([(true,"Photo","photo.on.rectangle"),(false,"Quote","quote.opening")],id:\.0){item in
                let active = photo == item.0
                Button{
                    Touch.tap()
                    if !item.0 && preparing {
                        photoTask?.cancel()
                        photoTask = nil
                        preparing = false
                        selection = nil
                    }
                    failure = nil
                    if reduced { photo = item.0 }
                    else { withAnimation(.spring(response:0.28,dampingFraction:0.80)){ photo = item.0 } }
                }label:{
                    ZStack{
                        if active {
                            Capsule()
                                .fill(Color.white)
                                .shadow(color:Palette.purple.opacity(0.10),radius:3,x:0,y:1)
                                .matchedGeometryEffect(id:"composer-type",in:segmentMotion)
                        }
                        Label(item.1,systemImage:item.2)
                            .font(.system(size:13,weight:.semibold))
                            .foregroundColor(active ? Palette.violet : Palette.muted)
                    }
                    .frame(maxWidth:.infinity).frame(height:38)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(item.0 ? "composer.type.photo" : "composer.type.quote")
            }
        }
        .padding(4)
        .background(Palette.lavender,in:Capsule())
        .zIndex(10)
    }
    private var collectionSwitcher:some View {
        HStack(spacing:4){
            ForEach(PhotoCollection.allCases){item in
                let active = collectionBinding.wrappedValue == item
                Button{Touch.tap();if reduced{collectionBinding.wrappedValue=item}else{withAnimation(.spring(response:0.28,dampingFraction:0.80)){collectionBinding.wrappedValue=item}}}label:{
                    ZStack{
                        if active {
                            Capsule()
                                .fill(Color.white)
                                .shadow(color:Palette.purple.opacity(0.10),radius:3,x:0,y:1)
                                .matchedGeometryEffect(id:"composer-collection",in:segmentMotion)
                        }
                        Text(item.title)
                            .font(.system(size:13,weight:.semibold))
                            .foregroundColor(active ? Palette.violet : Palette.muted)
                    }
                    .frame(maxWidth:.infinity).frame(height:36)
                    .contentShape(Capsule())
                }.buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Palette.lavender,in:Capsule())
        .accessibilityIdentifier("composer.photo.collection")
        .zIndex(5)
    }
    private func clearSelectedPhoto() {
        Touch.tap()
        photoTask?.cancel()
        photoTask = nil
        preparing = false
        draft.photo = nil
        selection = nil
        failure = nil
        persist()
    }
    private func resetDraft() {
        photoTask?.cancel()
        photoTask = nil
        preparing = false
        selection = nil
        failure = nil
        hadRestoredDraft = false
        draft = PostDraft(collection: request.collection, photoType: photo)
        universe.vault.remove(draftKey)
    }
    private func discardAndDismiss() {
        photoTask?.cancel()
        photoTask = nil
        preparing = false
        selection = nil
        committed = true
        universe.vault.remove(draftKey)
        dismiss()
    }
    private func handleCancel() {
        Touch.tap()
        if hasUnsavedContent {
            confirmCancel = true
        } else {
            photoTask?.cancel()
            photoTask = nil
            preparing = false
            if request.post == nil {
                committed = true
                universe.vault.remove(draftKey)
            }
            dismiss()
        }
    }
    private func loadPickedPhoto(_ item:PhotosPickerItem) {
        photoTask?.cancel()
        preparing = true
        failure = nil
        photoTask = Task {
            defer {
                if !Task.isCancelled {
                    preparing = false
                    photoTask = nil
                }
            }
            do {
                guard let bytes = try await item.loadTransferable(type:Data.self), bytes.count <= 25_000_000 else {
                    guard !Task.isCancelled else { return }
                    throw ServerError(message:"Choose a picture smaller than 25 MB.",status:400)
                }
                guard !Task.isCancelled else { return }
                let prepared = try await Task.detached(priority:.userInitiated){ try Self.preparePhoto(bytes) }.value
                guard !Task.isCancelled else { return }
                draft.photo = prepared
                persist()
                Touch.tap(true)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
            }
        }
    }
    private var mediaCard:some View {
        VStack(spacing:12){
            if photo {
                collectionSwitcher
                ZStack(alignment:.topTrailing){
                    PhotosPicker(selection:$selection,matching:.images,photoLibrary:.shared()){
                        ZStack(alignment:.bottom){
                            GeometryReader { geo in
                                Group {
                                    if let bytes=draft.photo,let image=UIImage(data:bytes){
                                        Image(uiImage:image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width:geo.size.width,height:geo.size.height)
                                            .clipped()
                                    } else if let post=request.post {
                                        CachedPhoto(source:post.imageURL,living:false)
                                            .frame(width:geo.size.width,height:geo.size.height)
                                            .clipped()
                                    } else {
                                        VStack(spacing:12){
                                            Image(systemName:"photo.badge.plus")
                                                .font(.system(size:26,weight:.semibold))
                                                .foregroundColor(Palette.violet)
                                                .frame(width:58,height:58)
                                                .background(.white,in:Circle())
                                                .shadow(color:Palette.purple.opacity(0.14),radius:8,y:3)
                                            Text("Tap to choose a photo").font(.system(size:15,weight:.semibold)).foregroundColor(Palette.ink)
                                            Text("A moment worth keeping close").font(.system(size:12)).foregroundColor(Palette.muted)
                                        }
                                        .frame(width:geo.size.width,height:geo.size.height)
                                        .background(Palette.gradient)
                                    }
                                }
                            }
                            .allowsHitTesting(false)
                            if preparing {
                                HStack(spacing:8){
                                    ProgressView().tint(.white).scaleEffect(0.85)
                                    Text("Preparing photo…").font(.system(size:12,weight:.semibold)).foregroundColor(.white)
                                }
                                .padding(.horizontal,14).padding(.vertical,7)
                                .background(Color.black.opacity(0.62),in:Capsule())
                                .padding(.bottom,12)
                            } else if draft.photo != nil || request.post != nil {
                                Label("Change photo",systemImage:"photo.on.rectangle")
                                    .font(.system(size:12,weight:.semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal,14).padding(.vertical,7)
                                    .background(Color.black.opacity(0.55),in:Capsule())
                                    .padding(.bottom,12)
                            }
                        }
                        .frame(maxWidth:.infinity)
                        .frame(height:240)
                        .clipShape(RoundedRectangle(cornerRadius:24,style:.continuous))
                        .overlay(RoundedRectangle(cornerRadius:24,style:.continuous).stroke(Palette.purple.opacity(0.14),lineWidth:1))
                        .contentShape(RoundedRectangle(cornerRadius:24,style:.continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(preparing)
                    if draft.photo != nil || preparing {
                        Button(action:clearSelectedPhoto){
                            Image(systemName:"xmark")
                                .font(.system(size:13,weight:.bold))
                                .foregroundColor(.white)
                                .frame(width:34,height:34)
                                .background(Color.black.opacity(0.62),in:Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.35),lineWidth:1))
                        }
                        .buttonStyle(.plain)
                        .padding(12)
                        .accessibilityLabel(preparing ? "Cancel photo" : "Remove photo")
                        .accessibilityIdentifier("composer.photo.remove.top")
                    }
                }
                HStack(spacing:10){
                    PhotosPicker(selection:$selection,matching:.images,photoLibrary:.shared()){
                        Label(preparing ? "Preparing…":draft.photo==nil ? "Choose a photo":"Change photo",systemImage:"photo.on.rectangle")
                            .font(.system(size:14,weight:.semibold))
                            .foregroundColor(Palette.violet)
                            .frame(maxWidth:.infinity).frame(height:44)
                            .background(.white,in:Capsule())
                            .overlay(Capsule().stroke(Palette.lavender,lineWidth:1.2))
                    }.disabled(preparing)
                    if draft.photo != nil || preparing {
                        Button(role:.destructive,action:clearSelectedPhoto){
                            Label(preparing ? "Cancel" : "Remove",systemImage:preparing ? "xmark" : "trash")
                                .font(.system(size:13,weight:.semibold))
                                .foregroundColor(Color(red:165/255,green:52/255,blue:82/255))
                                .padding(.horizontal,16).frame(height:44)
                                .background(Color(red:1,green:244/255,blue:248/255),in:Capsule())
                                .overlay(Capsule().stroke(Color(red:232/255,green:196/255,blue:208/255),lineWidth:1.2))
                        }
                        .accessibilityIdentifier("composer.photo.remove")
                    }
                }
            } else {
                Text(draft.text.isEmpty ? "Your words, kept close. ♡":"“\(draft.text)”")
                    .font(.custom("Manrope-Regular",size:23)).lineSpacing(7).lineLimit(8)
                    .multilineTextAlignment(.center).padding(26)
                    .frame(maxWidth:.infinity,minHeight:190)
                    .background(Palette.gradient,in:RoundedRectangle(cornerRadius:24,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:24,style:.continuous).stroke(Palette.purple.opacity(0.14),lineWidth:1))
            }
        }
    }
    var body:some View {
        NavigationStack{ScrollView{VStack(alignment:.leading,spacing:14){
            authorCard
            if hadRestoredDraft && request.post == nil { draftRestoredBanner }
            if request.post==nil { typeSwitcher }
            mediaCard
            VStack(alignment:.leading,spacing:12){
                HStack{
                    Text(photo ? "CAPTION":"YOUR WORDS").font(.system(size:10,weight:.bold)).tracking(2).foregroundColor(Palette.purple)
                    Spacer()
                    Text("\(draft.text.count) / \(photo ? 1000:10000)").font(.caption).foregroundColor(draft.text.count > (photo ? 1000:10000) ? .red : Palette.muted)
                }
                ZStack(alignment:.topLeading){
                    TextEditor(text:$draft.text)
                        .frame(minHeight:photo ? 104 : 132)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(Palette.background,in:RoundedRectangle(cornerRadius:16,style:.continuous))
                        .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).stroke(Palette.lavender,lineWidth:1))
                        .accessibilityLabel(photo ? "Post caption":"Quote text")
                    if draft.text.isEmpty {
                        Text(photo ? "Write a caption… (optional)" : "Write something from the heart…")
                            .font(.subheadline)
                            .foregroundColor(Palette.muted.opacity(0.65))
                            .padding(.horizontal,16).padding(.vertical,18)
                            .allowsHitTesting(false)
                    }
                }
                if !photo {
                    Text("LITTLE NOTE").font(.system(size:10,weight:.bold)).tracking(2).foregroundColor(Palette.purple).padding(.top,2)
                    TextField("A little note · optional",text:$draft.note,axis:.vertical)
                        .lineLimit(2...5).padding(12)
                        .background(Palette.background,in:RoundedRectangle(cornerRadius:16,style:.continuous))
                        .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).stroke(Palette.lavender,lineWidth:1))
                }
                HStack(spacing:8){
                    DatePicker("A day to remember",selection:$draft.date,displayedComponents:.date)
                        .font(.subheadline.weight(.medium))
                    if !Calendar.current.isDateInToday(draft.date) {
                        Button("Today"){
                            Touch.tap()
                            draft.date = Date()
                        }
                        .font(.system(size:12,weight:.semibold))
                        .foregroundColor(Palette.violet)
                        .padding(.horizontal,10).padding(.vertical,5)
                        .background(Palette.lavender,in:Capsule())
                    }
                }
                .padding(.horizontal,14).padding(.vertical,10)
                .background(Palette.background,in:RoundedRectangle(cornerRadius:16,style:.continuous))
            }
            .padding(16)
            .background(.white,in:RoundedRectangle(cornerRadius:22,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:22,style:.continuous).stroke(Palette.lavender,lineWidth:1))
            Text("Saved on your phone first. Shared with both of us when connected.").font(.caption).foregroundColor(Palette.muted).padding(.horizontal,4)
            if let failure {Text(failure).font(.subheadline).foregroundColor(.red)}
        }.padding(18)}
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background)
        .navigationTitle(request.post==nil ? (photo ? "New photo":"New quote"):"Edit post").navigationBarTitleDisplayMode(.inline)
        .toolbar{
            ToolbarItem(placement:.cancellationAction){Button("Cancel",action:handleCancel)}
            ToolbarItem(placement:.confirmationAction){Button(request.post==nil ? "Share":"Save",action:save).fontWeight(.semibold).disabled(preparing || draft.text.count>(photo ? 1000:10000) || (!photo && draft.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) || (photo && draft.photo==nil && request.post==nil))}
            ToolbarItemGroup(placement:.keyboard){
                Spacer()
                Button("Done"){
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
                }.fontWeight(.semibold)
            }
        }
        .confirmationDialog("Leave this post?",isPresented:$confirmCancel,titleVisibility:.visible){
            Button("Discard draft",role:.destructive,action:discardAndDismiss)
            Button("Save draft & close"){
                photoTask?.cancel()
                photoTask = nil
                preparing = false
                persist()
                dismiss()
            }
            Button("Keep editing",role:.cancel){}
        }message:{Text("You can discard this draft or save it for later.")}
        }
        .onAppear{
            guard !restored else { return }
            restored = true
            photo = request.photo
            if let saved = universe.vault.value(draftKey,as:PostDraft.self) {
                let hasSavedBody = saved.photo != nil || !saved.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !saved.note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
                if hasSavedBody {
                    draft = saved
                    photo = saved.photoType ?? request.photo
                    hadRestoredDraft = (request.post == nil)
                }
            } else if let post = request.post {
                draft.text = post.content
                draft.note = post.note ?? ""
                draft.date = Self.day.date(from:post.date) ?? Date()
            }
            if draft.collection == nil { draft.collection = request.post?.photoCollection ?? request.collection }
        }
        .onChange(of:selection){ newItem in
            guard let picked = newItem else { return }
            selection = nil
            loadPickedPhoto(picked)
        }
        .task(id:draft.text+draft.note){do{try await Task.sleep(nanoseconds:700_000_000)}catch{return};persist()}
        .onChange(of:photo){draft.photoType=$0;persist()}
        .onChange(of:draft.date){_ in persist()}
        .onDisappear{
            photoTask?.cancel()
            photoTask = nil
            if hasUnsavedContent || request.post != nil { persist() }
        }
    }
    static var day:DateFormatter{let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.dateFormat="yyyy-MM-dd";return f}
    private func persist(){guard restored,!committed else{return};do{try universe.vault.save(draftKey,draft)}catch{failure=error.localizedDescription}}
    private func save(){
        let operation=UUID().uuidString.lowercased()
        var body:[String:Any]=["action":(request.post==nil ? "add":"update")+(photo ? "Photo":"Quote"),"date":Self.day.string(from:draft.date),photo ? "caption":"text":draft.text.trimmingCharacters(in:.whitespacesAndNewlines),"note":draft.note,"author":universe.actor,"operationId":operation]
        if let post=request.post{body["id"]=post.id;body["expectedVersion"]=post.editVersion ?? ""}
        if photo,let bytes=draft.photo{body["photo"]="data:image/jpeg;base64,"+bytes.base64EncodedString()}
        if photo{body["collection"]=(draft.collection ?? request.post?.photoCollection ?? request.collection).rawValue}
        committed=true
        do{try universe.enqueue("/api/memories",body)}catch{failure=error.localizedDescription;committed=false;return}
        universe.vault.remove(draftKey)
        WidgetBridge.refresh(universe)
        Touch.tap(true)
        universe.showToast(request.post==nil ? "Saved for both of us ♡" : "Changes saved ♡")
        dismiss()
    }
    static func preparePhoto(_ data:Data)throws->Data {
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:1600,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary)else{throw ServerError(message:"This picture couldn’t be read. Try another photo.",status:400)}
        var bitmap=UIImage(cgImage:image)
        for _ in 0..<6 {
            let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
            bitmap=UIGraphicsImageRenderer(size:bitmap.size,format:format).image{ctx in UIColor.white.setFill();ctx.fill(CGRect(origin:.zero,size:bitmap.size));bitmap.draw(in:CGRect(origin:.zero,size:bitmap.size))}
            for quality in [0.88,0.75,0.6,0.45] {if let result=bitmap.jpegData(compressionQuality:quality),result.count<=310_000{return result}}
            let size=CGSize(width:bitmap.size.width*0.75,height:bitmap.size.height*0.75)
            bitmap=UIGraphicsImageRenderer(size:size,format:format).image{_ in bitmap.draw(in:CGRect(origin:.zero,size:size))}
        }
        throw ServerError(message:"This picture needs a smaller copy. Try another photo.",status:400)
    }
}
struct CommentsView:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    let post:Post
    @State private var text=""
    private let quickReplies=["Love this ♡","So cute 🥺","Miss you","My favorite ✨"]
    private var key:String{"comment-draft:"+universe.actor+":"+post.key}
    private var rows:[Comment]{universe.current(post).social?.comments ?? []}
    var body:some View {
        NavigationStack{VStack(spacing:0){
            ScrollViewReader{proxy in ScrollView{LazyVStack(alignment:.leading,spacing:16){
                if rows.isEmpty {Text("Be the first to leave a little love. ♡").foregroundColor(Palette.muted).padding(.vertical,40)}
                ForEach(rows){comment in HStack(alignment:.top,spacing:12){Avatar(actor:comment.author,size:34);VStack(alignment:.leading,spacing:7){Text(Post.name(comment.author)).font(.system(size:13,weight:.semibold));Text(comment.text).font(.system(size:15));Text(String(comment.createdAt.prefix(10))).font(.caption2).foregroundColor(Palette.muted)};Spacer()}.card().id(comment.id).contextMenu{
                    Button("Copy comment",systemImage:"doc.on.doc"){UIPasteboard.general.string=comment.text;Touch.tap();universe.showToast("Copied ♡")}
                    if comment.author==universe.actor{Button("Remove comment",role:.destructive){do{try universe.enqueue("/api/memories",["action":"removeComment","kind":post.kind,"id":post.id,"actor":universe.actor,"commentId":comment.id])}catch{universe.error=error.localizedDescription}}}
                }}
            }.padding(20)}.scrollDismissesKeyboard(.interactively).onChange(of:rows.count){_ in if let last=rows.last{withAnimation{proxy.scrollTo(last.id,anchor:.bottom)}}}}
            if text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:7){
                        ForEach(quickReplies,id:\.self){chip in
                            Button{Touch.tap();text=chip}label:{
                                Text(chip)
                                    .font(.system(size:12,weight:.medium))
                                    .foregroundColor(Palette.violet)
                                    .padding(.horizontal,12).padding(.vertical,7)
                                    .background(.white,in:Capsule())
                                    .overlay(Capsule().stroke(Palette.lavender,lineWidth:1))
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal,16).padding(.top,8)
                }
            }
            HStack(alignment:.bottom,spacing:12){Avatar(actor:universe.actor,size:34);TextField("Leave a little love…",text:$text,axis:.vertical).lineLimit(1...5).padding(12).background(.white,in:RoundedRectangle(cornerRadius:18));Button(action:send){Image(systemName:"arrow.up").font(.system(size:18,weight:.semibold)).frame(width:44,height:44).foregroundColor(.white).background(Palette.purple,in:Circle())}.accessibilityLabel("Send comment").disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || text.count>1000)}.padding(16)
        }.background(Palette.background).navigationTitle("A little conversation").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.confirmationAction){Button("Done"){dismiss()}}}}
            .presentationDetents([.large]).onAppear{text=universe.vault.value(key,as:String.self) ?? ""}
            .onDisappear{try? universe.vault.save(key,text)}
            .task(id:text){do{try await Task.sleep(nanoseconds:500_000_000)}catch{return};try? universe.vault.save(key,text)}
    }
    private func send(){do{try universe.comment(post,text.trimmingCharacters(in:.whitespacesAndNewlines));text="";try? universe.vault.save(key,"");Touch.tap(true)}catch{universe.error=error.localizedDescription}}
}
