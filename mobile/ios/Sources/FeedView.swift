import SwiftUI
import UIKit
import ImageIO

struct FeedView:View {
    @EnvironmentObject private var universe:UniverseStore
    var mode:Int
    @Binding var savedOnly:Bool
    @Binding var photoSection:PhotoSection
    @Binding var memoryTab:Int
    var create:(Bool)->Void
    var corner:()->Void
    var openJar:()->Void = {}
    var navigate:(Int)->Void
    @State private var comments:PostSelection?
    @State private var viewer:PostSelection?
    @State private var edit:ComposeRequest?
    @State private var deletion:PostSelection?
    @State private var shortcut:BookRoute?
    @State private var heartHistory=false
    @State private var searchQuery=""
    private var home:Bool{mode==0 && !savedOnly}
    var posts:[Post]{
        let q=searchQuery.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return universe.memories.posts.filter{post in
            if savedOnly && !universe.bookmarks.contains(post.key) { return false }
            if mode==1 {
                if memoryTab==1 && !photoSection.includes(post) { return false }
                if memoryTab==2 && post.isPhoto { return false }
            }
            if !q.isEmpty {
                let hay=[post.text,post.caption,post.note,post.name,post.date].compactMap{$0}.joined(separator:" ").lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
    }
    private var memoriesSwitcher:some View{
        Picker("Memories",selection:$memoryTab){
            Label("All",systemImage:"days").tag(0)
            Label("Photos",systemImage:"photo.on.rectangle").tag(1)
            Label("Quotes",systemImage:"text.quote").tag(2)
            Label("Music",systemImage:"music.note").tag(3)
        }.pickerStyle(.segmented).accessibilityIdentifier("memories.section.filter")
    }

    private func quoteBackgrounds(for list:[Post])->[String:Int]{
        var result:[String:Int]=[:],previous = -1
        for post in list where !post.isPhoto {let index=QuoteBackgrounds.next(post.id.isEmpty ? post.text ?? "":post.id,after:previous);result[post.key]=index;previous=index}
        return result
    }
    var body:some View {
        ScrollViewReader{proxy in
            ScrollView{LazyVStack(spacing:12){
                header.id("top")
                if mode==1 && memoryTab==3 {
                    SoundtrackView(embedded:true)
                } else {
                    if mode==1 && memoryTab==2 && !savedOnly {QuoteCarousel().padding(.horizontal,18)}
                    let currentPosts=posts
                    let backgrounds=quoteBackgrounds(for:currentPosts)
                    ForEach(currentPosts){post in PostCard(post:post,backgroundIndex:backgrounds[post.key] ?? 0,comments:{comments=PostSelection(post:post)},open:{viewer=PostSelection(post:post)},edit:{edit=ComposeRequest(photo:post.isPhoto,post:post,collection:post.photoCollection)},delete:{deletion=PostSelection(post:post)})}
                    if currentPosts.isEmpty && !searchQuery.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                        VStack(spacing:10){
                            Text("No memories matched “\(searchQuery.trimmingCharacters(in:.whitespacesAndNewlines))”.")
                                .font(.footnote).foregroundColor(Palette.muted)
                            Button("Clear search"){Touch.tap();searchQuery=""}
                                .font(.system(size:13,weight:.semibold))
                                .foregroundColor(Palette.violet)
                                .padding(.horizontal,16).padding(.vertical,8)
                                .background(.white,in:Capsule())
                                .overlay(Capsule().stroke(Palette.lavender,lineWidth:1))
                        }.padding(30)
                    } else {
                        Text(currentPosts.isEmpty ? "Our next favorite moment starts with you. ♡":"All caught up. More little moments soon. ♡").font(.footnote).foregroundColor(Palette.muted).padding(30)
                    }
                }
            }.padding(.bottom,112)}
            .scrollDismissesKeyboard(.interactively)
            .refreshable{await universe.refresh()}
            .onReceive(NotificationCenter.default.publisher(for:.scrollToTop)){n in if (n.object as? Int)==mode{withAnimation(.easeOut(duration:0.28)){proxy.scrollTo("top",anchor:.top)}}}
        }
        .sheet(item:$comments){selection in CommentsView(post:selection.post)}
        .sheet(item:$shortcut){route in BookView(personal:route.personal,initialChapter:route.chapter)}
        .sheet(isPresented:$heartHistory){HeartHistoryView()}
        .sheet(item:$edit){ComposerView(request:$0)}
        .fullScreenCover(item:$viewer){selection in PhotoViewer(post:selection.post,collection:mode==1 && memoryTab==1 ? photoSection.collection:nil)}
        .confirmationDialog("Delete this shared post?",isPresented:Binding(get:{deletion != nil},set:{if !$0{deletion=nil}}),titleVisibility:.visible){
            Button("Delete post",role:.destructive){guard let post=deletion?.post else{return};do{try universe.enqueue("/api/memories",["action":post.isPhoto ? "removePhoto":"removeQuote","id":post.id,"expectedVersion":post.editVersion ?? ""])}catch{universe.error=error.localizedDescription};deletion=nil}
        }message:{Text("This removes it from both phones and the website.")}
    }
    private var header:some View {
        VStack(alignment:.leading,spacing:home ? 8:14){
            if home {
                HStack(spacing:6){story("Create","plus"){create(true)};story("Our corner","heart",action:corner);story("Saved","bookmark"){savedOnly.toggle()}}.padding(.horizontal,16)
            } else {
                HStack(spacing:8){
                    story("Create","plus"){create(memoryTab != 2)}
                    story("Our corner","heart",action:corner)
                    story("Our days","sparkles"){navigate(2)}
                    story(savedOnly ? "All posts":"Saved","bookmark"){savedOnly.toggle()}
                }.padding(.horizontal,16).padding(.vertical,4)
            }
            if mode==0 && !savedOnly {HomeHub(open:{shortcut=$0},openHistory:{heartHistory=true},openJar:openJar)}
            if !home {VStack(alignment:.leading,spacing:10){
                Text(savedOnly ? "SAVED FOR US":mode==1 ? (memoryTab==3 ? "OUR SOUNDTRACK":memoryTab==2 ? "WORDS WORTH KEEPING":"MOMENTS WORTH KEEPING"):"OUR LITTLE US").font(.system(size:10,weight:.bold)).tracking(2).foregroundColor(Palette.purple)
                Text(savedOnly ? "Kept close.":mode==1 ? (memoryTab==3 ? "Music.":memoryTab==2 ? "Quotes.":memoryTab==1 ? (photoSection == .photography ? "Photography.":"Photos."):"Our memories."):"Our little us.").font(.custom("Manrope-Bold",size:28))
                if mode==1 {
                    memoriesSwitcher
                    if memoryTab==1 {
                        Picker("Photo collection",selection:$photoSection){ForEach(PhotoSection.allCases){Text($0.title).tag($0)}}.pickerStyle(.segmented).accessibilityIdentifier("photos.collection.filter")
                    }
                    if memoryTab != 3 {
                        HStack(spacing:8){
                            Image(systemName:"magnifyingglass").foregroundColor(Palette.muted)
                            TextField("Search quotes, captions, dates…",text:$searchQuery).font(.subheadline)
                            if !searchQuery.isEmpty {
                                Text("\(posts.count)").font(.system(size:11,weight:.bold)).foregroundColor(Palette.violet).padding(.horizontal,7).padding(.vertical,2).background(Palette.lavender,in:Capsule())
                                Button{Touch.tap();searchQuery=""}label:{Image(systemName:"xmark.circle.fill").foregroundColor(Palette.muted)}
                            }
                        }.padding(.horizontal,12).padding(.vertical,10).background(.white,in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).stroke(Palette.lavender,lineWidth:1))
                    }
                }
                if memoryTab != 3 {
                    Button{create(memoryTab != 2)}label:{HStack(spacing:12){Avatar(actor:universe.actor);Text("Something to share, \(universe.name)?").font(.subheadline).foregroundColor(Palette.muted);Spacer();Image(systemName:"plus").foregroundColor(Palette.purple)}.padding(14).background(.white,in:RoundedRectangle(cornerRadius:22)).overlay(RoundedRectangle(cornerRadius:22).stroke(Palette.lavender,lineWidth:1))}
                }
            }.padding(.horizontal,22)}
        }.padding(.top,mode==0 ? 2:12).padding(.bottom,home ? 0:6)
    }
    private func story(_ text:String,_ symbol:String,action:@escaping()->Void)->some View {
        let activeSaved = (text == "Saved" || text == "All posts") && savedOnly
        return Button{Touch.tap();action()}label:{
            Label(text,systemImage:symbol)
                .font(.system(size:12,weight:.semibold))
                .lineLimit(1)
                .padding(.horizontal,6)
                .frame(maxWidth:.infinity,minHeight:44)
                .background(activeSaved ? Palette.purple:.white,in:Capsule())
                .foregroundColor(activeSaved ? .white:Palette.ink)
                .overlay(Capsule().stroke(activeSaved ? Palette.purple:Palette.lavender,lineWidth:1))
        }
    }
}
final class PhotoMemory {
    static let shared=NSCache<NSString,UIImage>()
    static func configure(){shared.totalCostLimit=96*1024*1024;shared.countLimit=100}
}
struct CachedPhoto:View {
    @EnvironmentObject private var universe:UniverseStore
    let source:String
    var living=true
    var fitContent=false
    @State private var bitmap:UIImage?
    @State private var loading:Bool
    init(source:String,living:Bool=true,fitContent:Bool=false){
        self.source=source
        self.living=living
        self.fitContent=fitContent
        PhotoMemory.configure()
        if let cached=PhotoMemory.shared.object(forKey:source as NSString){
            _bitmap=State(initialValue:cached)
            _loading=State(initialValue:false)
        } else {
            _bitmap=State(initialValue:nil)
            _loading=State(initialValue:true)
        }
    }
    @ViewBuilder var body:some View {
        if fitContent {picture.aspectRatio(bitmap.map{$0.size.width / max(1,$0.size.height)} ?? 4/3,contentMode:.fit)}
        else {picture}
    }
    private var picture:some View {
        ZStack{
            Palette.blue
            if let bitmap {Image(uiImage:bitmap).resizable().scaledToFit()}
            else if loading {ProgressView().tint(Palette.purple)}
            else {VStack(spacing:10){Image(systemName:"photo").font(.title);Text("Connect to finish saving this picture").font(.caption).multilineTextAlignment(.center)}.foregroundColor(Palette.muted).padding()}
        }.clipped()
        .task(id:source){
            PhotoMemory.configure()
            if let cached=PhotoMemory.shared.object(forKey:source as NSString){bitmap=cached;loading=false;return}
            loading=true
            if let data=await universe.image(source){
                let image=await Task.detached(priority:.userInitiated){Self.thumbnail(data)}.value
                guard !Task.isCancelled else{return}
                if let image{PhotoMemory.shared.setObject(image,forKey:source as NSString,cost:Int(image.size.width*image.size.height*4))}
                bitmap=image
            }
            loading=false
        }
        .accessibilityElement(children:.ignore).accessibilityLabel("Our shared photo").accessibilityValue(bitmap == nil ? "Loading image":"Saved image")
    }
    static func thumbnail(_ data:Data)->UIImage?{
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:1200,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary)else{return nil}
        let uiImage=UIImage(cgImage:image)
        return uiImage.preparingForDisplay() ?? uiImage
    }
}
enum QuoteBackgrounds {
    static let count=10
    static func next(_ key:String,after previous:Int)->Int {
        var hash=0
        for value in key.utf16 {hash=(hash*31+Int(value)) & 0x7fffffff}
        let choice=hash % count
        return choice == previous ? (choice+1+(hash/count) % (count-1)) % count:choice
    }
    static func source(_ index:Int)->String{String(format:"assets/quote-backgrounds/orbit-%02d.jpg",index+1)}
}
struct QuoteBackdrop:View {
    @EnvironmentObject private var universe:UniverseStore
    let index:Int
    @State private var bitmap:UIImage?
    init(index:Int){
        self.index=index
        PhotoMemory.configure()
        let key=("quote-bg:" + QuoteBackgrounds.source(index)) as NSString
        _bitmap=State(initialValue:PhotoMemory.shared.object(forKey:key))
    }
    var body:some View {
        GeometryReader{geometry in
            ZStack{Palette.blue;if let bitmap{Image(uiImage:bitmap).resizable().scaledToFill()}}
                .frame(width:geometry.size.width,height:geometry.size.height).clipped()
        }.task(id:index){
            PhotoMemory.configure()
            let src=QuoteBackgrounds.source(index)
            let key=("quote-bg:" + src) as NSString
            if let cached=PhotoMemory.shared.object(forKey:key){bitmap=cached;return}
            if let data=await universe.image(src){
                let image=await Task.detached(priority:.userInitiated){CachedPhoto.thumbnail(data)}.value
                if let image{PhotoMemory.shared.setObject(image,forKey:key,cost:Int(image.size.width*image.size.height*4))}
                bitmap=image
            }
        }.accessibilityHidden(true)
    }
}
struct PostCard:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.accessibilityReduceMotion) private var reduced
    var post:Post
    var backgroundIndex=0
    var comments:()->Void
    var open:()->Void
    var edit:()->Void
    var delete:()->Void
    @State private var burst=false
    @State private var expanded=false
    private let emojis=["♡","😂","🥹","✨","🔥","💋"]
    var liked:Bool{post.social?.likes[universe.actor] ?? false}
    var myReaction:String{post.social?.reactions[universe.actor] ?? ""}
    var reactionSummary:String {
        let r=post.social?.reactions ?? [:]
        var parts:[String]=[]
        if let a=r["asnat"],!a.isEmpty { parts.append("Asnat \(a)") }
        if let y=r["youssef"],!y.isEmpty { parts.append("Youssef \(y)") }
        return parts.joined(separator:" · ")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:11){Avatar(actor:post.author ?? "us");VStack(alignment:.leading,spacing:3){Text(post.name).font(.system(size:14,weight:.semibold));Text((post.isPhoto ? "A moment":"A thought")+(post.date.isEmpty ? "":" · "+post.date)+(post.pending==true ? " · saved offline":"")).font(.system(size:11)).foregroundColor(Palette.muted)};Spacer()
                Menu{
                    Button("Edit post",systemImage:"pencil",action:edit)
                    if !post.content.isEmpty {
                        Button(post.isPhoto ? "Copy caption" : "Copy quote",systemImage:"doc.on.doc"){
                            UIPasteboard.general.string=post.content
                            Touch.tap()
                            universe.showToast(post.isPhoto ? "Caption copied ♡" : "Quote copied ♡")
                        }
                    }
                    Button(universe.bookmarks.contains(post.key) ? "Remove from saved":"Save post",systemImage:"bookmark"){
                        let willSave = !universe.bookmarks.contains(post.key)
                        universe.bookmark(post)
                        universe.showToast(willSave ? "Saved for later ♡" : "Removed from saved")
                    }
                    Button("Delete post",systemImage:"trash",role:.destructive,action:delete)
                }label:{Image(systemName:"ellipsis").frame(width:44,height:44)}.accessibilityLabel("Post options")
            }.padding(.leading,14).padding(.trailing,6).padding(.vertical,8)
            ZStack{
                if post.isPhoto {CachedPhoto(source:post.imageURL,fitContent:true)}
                else {Text("“\(post.text ?? "")”").font(.custom("Manrope-Regular",size:(post.text?.count ?? 0)>300 ? 20:24)).lineSpacing(7).lineLimit(expanded ? nil:9).multilineTextAlignment(.center).padding(24).frame(maxWidth:.infinity).background{QuoteBackdrop(index:backgroundIndex)}}
            }.overlay{if burst {Image(systemName:"heart.fill").font(.system(size:84)).foregroundColor(.white).shadow(color:Palette.purple.opacity(0.3),radius:15).scaleEffect(burst ? 1:0.1).transition(.scale.combined(with:.opacity))}}.clipShape(RoundedRectangle(cornerRadius:18)).padding(.horizontal,10).contentShape(Rectangle()).accessibilityElement(children:.contain).accessibilityIdentifier("Post media")
                .onTapGesture(count:2){Touch.tap(true);universe.like(post,true);withAnimation(reduced ? nil:.spring(response:0.3,dampingFraction:0.6)){burst=true};Task{try? await Task.sleep(nanoseconds:850_000_000);withAnimation{burst=false}}}
                .onTapGesture{open()}
            HStack{Spacer();Text("♡  Kept close").font(.system(size:11,weight:.medium)).foregroundColor(Palette.purple).padding(.horizontal,12).padding(.vertical,5).background(Palette.lavender,in:Capsule());Spacer()}.padding(.vertical,7).accessibilityHidden(true)
            Divider().overlay(Palette.lavender).padding(.horizontal,14)
            HStack(spacing:6){
                Button{Touch.tap();withAnimation(.spring(response:0.3,dampingFraction:0.5)){universe.like(post,!liked)}}label:{Image(systemName:liked ? "heart.fill":"heart").foregroundColor(liked ? Palette.purple:Palette.ink).scaleEffect(liked ? 1.08:1).frame(width:44,height:48)}.accessibilityLabel(liked ? "Unlike post":"Like post")
                Button(action:comments){Image(systemName:"bubble.right").frame(width:44,height:48)}.accessibilityLabel("Comments")
                ShareLink(item:post.content+"\n\nOur little universe ♡\n"+UniverseStore.site){Image(systemName:"paperplane").frame(width:44,height:48)}
                Spacer();Button{Touch.tap();let willSave = !universe.bookmarks.contains(post.key);universe.bookmark(post);universe.showToast(willSave ? "Saved for later ♡" : "Removed from saved")}label:{Image(systemName:universe.bookmarks.contains(post.key) ? "bookmark.fill":"bookmark").foregroundColor(universe.bookmarks.contains(post.key) ? Palette.purple : Palette.ink).frame(width:44,height:48)}.accessibilityLabel("Save post")
            }.font(.system(size:22,weight:.light)).padding(.horizontal,10)
            HStack(spacing:6){
                ForEach(emojis,id:\.self){emoji in
                    Button{Touch.tap();universe.react(post,emoji)}label:{
                        Text(emoji).font(.system(size:15)).frame(minWidth:34,minHeight:30)
                            .background(myReaction==emoji ? Palette.lavender:Palette.background,in:Capsule())
                            .overlay(Capsule().stroke(myReaction==emoji ? Palette.purple:Palette.lavender,lineWidth:1))
                    }.accessibilityLabel("React \(emoji)")
                }
                Spacer()
            }.padding(.horizontal,18).padding(.bottom,8)
            VStack(alignment:.leading,spacing:9){
                Text(likeText + (reactionSummary.isEmpty ? "":" · "+reactionSummary)).font(.system(size:12,weight:.semibold))
                if let caption=post.isPhoto ? post.caption:post.note,!caption.isEmpty {Text(caption).font(.system(size:14)).lineLimit(expanded ? nil:3).onTapGesture{withAnimation{expanded.toggle()}}}
                if !post.isPhoto && (post.text?.count ?? 0)>260 {Button(expanded ? "Keep it little":"Read the whole quote"){withAnimation{expanded.toggle()}}.font(.caption)}
                Button(action:comments){Text(post.social?.comments.isEmpty==false ? "View all \(post.social?.comments.count ?? 0) comments":"Start our conversation").font(.system(size:13)).foregroundColor(Palette.muted)}
                if let last=post.social?.comments.last {Text("\(Post.name(last.author))  ").fontWeight(.semibold)+Text(last.text).font(.system(size:13))}
                Button(action:comments){HStack(spacing:9){Avatar(actor:universe.actor,size:25);Text("Leave a little love…").font(.system(size:12)).foregroundColor(Palette.muted);Spacer();Text("♡").foregroundColor(Palette.purple)}.padding(.horizontal,10).frame(minHeight:44).background(Palette.background,in:Capsule())}.padding(.top,3)
            }.padding(.horizontal,20).padding(.bottom,20)
        }.background(.white,in:RoundedRectangle(cornerRadius:24))
            .clipShape(RoundedRectangle(cornerRadius:24))
            .overlay(RoundedRectangle(cornerRadius:24).stroke(LinearGradient(colors:[Palette.blue,Palette.lavender],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1))
            .shadow(color:Palette.purple.opacity(0.055),radius:10,x:0,y:4)
            .padding(.horizontal,14)
    }
    private var likeText:String {
        let a=post.social?.likes["asnat"]==true,y=post.social?.likes["youssef"]==true
        return a && y ? "Liked by you both ♡":a ? "Liked by Asnat ♡":y ? "Liked by Youssef ♡":"A little love goes a long way"
    }
}
struct QuoteCarousel:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("motion-paused") private var motionPaused=false
    @State private var index=0
    @State private var backgroundIndex=0
    @State private var paused=false
    var body:some View {
        VStack(alignment:.leading,spacing:18){Text("WORDS I WANT US TO KEEP").font(.system(size:10,weight:.bold)).tracking(2).foregroundColor(Palette.purple)
            if !universe.memories.quotes.isEmpty {
                let quote=universe.memories.quotes[index % universe.memories.quotes.count]
                Text("“\(quote.text ?? "")”").font(.custom("Manrope-Regular",size:22)).lineSpacing(6).multilineTextAlignment(.center).padding(22).frame(maxWidth:.infinity).background{QuoteBackdrop(index:backgroundIndex)}.clipShape(RoundedRectangle(cornerRadius:18)).id(quote.id).transition(.opacity.combined(with:.move(edge:.trailing)))
                HStack{Button{move(-1)}label:{Image(systemName:"arrow.left").frame(width:48,height:44)};Spacer();Button(paused ? "Resume":"Pause"){paused.toggle()}.font(.caption);Spacer();Button{move(1)}label:{Image(systemName:"arrow.right").frame(width:48,height:44)}}
                Text("\(index % universe.memories.quotes.count+1) / \(universe.memories.quotes.count)").font(.caption).foregroundColor(Palette.muted)
            }
        }.padding(22).background(.white,in:RoundedRectangle(cornerRadius:24)).overlay(RoundedRectangle(cornerRadius:24).stroke(Palette.lavender,lineWidth:1)).clipShape(RoundedRectangle(cornerRadius:24))
        .gesture(DragGesture(minimumDistance:45).onEnded{move($0.translation.width<0 ? 1:-1)})
        .task{if let quote=universe.memories.quotes.first{backgroundIndex=QuoteBackgrounds.next(quote.id,after:-1)};while !Task.isCancelled{do{try await Task.sleep(nanoseconds:8_000_000_000)}catch{return};if !paused && !reduced && !motionPaused{move(1)}}}
    }
    private func move(_ delta:Int){let count=universe.memories.quotes.count;guard count>0 else{return};withAnimation(reduced ? nil:.easeInOut(duration:0.45)){index=(index+delta+count)%count;backgroundIndex=QuoteBackgrounds.next(universe.memories.quotes[index].id,after:backgroundIndex)}}
}
struct PhotoViewer:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    var post:Post
    var collection:PhotoCollection? = nil
    @State private var selected:String?
    @State private var scale:CGFloat=1
    @State private var lastScale:CGFloat=1
    @State private var offset=CGSize.zero
    @State private var savedOffset=CGSize.zero
    @State private var dismissDrag:CGFloat=0
    private var current:Post{universe.memories.posts.first{$0.key==(selected ?? post.key)} ?? post}
    private var galleryPhotos:[Post]{universe.memories.photos.filter{collection==nil || $0.photoCollection==collection}}
    private var counterLabel:String? {
        guard current.isPhoto,let idx=galleryPhotos.firstIndex(where:{$0.id==current.id}),!galleryPhotos.isEmpty else { return nil }
        return "\(idx + 1) / \(galleryPhotos.count)"
    }
    var body:some View {
        let backdropAlpha = max(0.35, 1.0 - Double(abs(dismissDrag)) / 320.0)
        return ZStack{Color.black.opacity(backdropAlpha).ignoresSafeArea()
            if current.isPhoto {
                CachedPhoto(source:current.imageURL,living:false)
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(x:offset.width,y:offset.height + dismissDrag)
                    .gesture(MagnificationGesture().onChanged{scale=min(5,max(1,lastScale*$0))}.onEnded{_ in lastScale=scale;if scale==1{offset = .zero;savedOffset = .zero}})
                    .simultaneousGesture(DragGesture().onChanged{value in
                        if scale > 1 {
                            offset = CGSize(width:savedOffset.width+value.translation.width,height:savedOffset.height+value.translation.height)
                        } else if abs(value.translation.height) > abs(value.translation.width) && value.translation.height > 0 {
                            dismissDrag = value.translation.height
                        }
                    }.onEnded{value in
                        if scale == 1 && dismissDrag > 110 {
                            dismiss()
                        } else if scale == 1 && dismissDrag > 0 {
                            withAnimation(.spring(response:0.28,dampingFraction:0.82)){ dismissDrag = 0 }
                        } else if scale == 1 && abs(value.translation.width) > 55 {
                            move(value.translation.width < 0 ? 1 : -1)
                        } else {
                            savedOffset = offset
                        }
                    })
                    .onTapGesture(count:2){withAnimation{scale=scale>1 ? 1:2.5;lastScale=scale;offset = .zero;savedOffset = .zero;dismissDrag = 0}}
            } else {
                ScrollView{Text(current.text ?? "").font(.custom("Manrope-Regular",size:26)).lineSpacing(10).padding(32).foregroundColor(.white)}
            }
            VStack{
                HStack(spacing:8){
                    if let countText = counterLabel {
                        Text(countText + (current.date.isEmpty ? "" : " · " + current.date))
                            .font(.system(size:12,weight:.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal,13).padding(.vertical,7)
                            .background(.ultraThinMaterial,in:Capsule())
                            .padding(.leading,16)
                    }
                    Spacer()
                    Button{dismiss()}label:{Image(systemName:"xmark").font(.title3).foregroundColor(.white).padding(15).background(.ultraThinMaterial,in:Circle())}.accessibilityLabel("Close photo").padding()
                }
                Spacer()
                if !current.content.isEmpty {
                    Text(current.content).font(.subheadline).foregroundColor(.white).multilineTextAlignment(.center).padding(.horizontal,22).padding(.bottom,10)
                }
                if current.isPhoto && galleryPhotos.count > 1 {
                    HStack{Button{move(-1)}label:{Image(systemName:"chevron.left").frame(width:60,height:48)}.accessibilityLabel("Previous photo");Spacer();Button{move(1)}label:{Image(systemName:"chevron.right").frame(width:60,height:48)}.accessibilityLabel("Next photo")}.foregroundColor(.white).padding(.horizontal,20)
                }
            }
        }
    }
    private func move(_ delta:Int){let photos=galleryPhotos;guard let index=photos.firstIndex(where:{$0.id==current.id}),!photos.isEmpty else{return};Touch.tap();scale=1;lastScale=1;offset = .zero;savedOffset = .zero;dismissDrag = 0;withAnimation(.easeInOut(duration:0.25)){selected=photos[(index+delta+photos.count)%photos.count].key}}
}
