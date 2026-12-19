import Foundation

struct Conversation: Codable, Equatable {
    var likes: [String: Bool] = [:]
    var reactions: [String: String] = [:]
    var comments: [Comment] = []
    enum CodingKeys: String, CodingKey { case likes, reactions, comments }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        likes = try c.decodeIfPresent([String: Bool].self, forKey: .likes) ?? [:]
        reactions = try c.decodeIfPresent([String: String].self, forKey: .reactions) ?? [:]
        comments = try c.decodeIfPresent([Comment].self, forKey: .comments) ?? []
    }
}
struct Comment: Codable, Identifiable, Equatable {
    var id: String
    var author: String
    var text: String
    var createdAt: String
}
struct HeartVibeInfo: Codable, Equatable {
    var vibe: String
    var label: String
    var symbol: String
    var sentAt: String
}
struct StatusNoteInfo: Codable, Equatable {
    var text: String
    var sentAt: String
    enum CodingKeys: String, CodingKey { case text, sentAt, updatedAt }
    init(text: String, sentAt: String) { self.text = text; self.sentAt = sentAt }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        sentAt = try c.decodeIfPresent(String.self, forKey: .sentAt) ?? c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        try c.encode(sentAt, forKey: .sentAt)
    }
}
struct NudgeInfo: Codable, Equatable {
    var id: String
    var from: String
    var to: String?
    var text: String
    var sentAt: String
}
struct DailyPromptHistoryItem: Codable, Identifiable, Equatable {
    var day: String
    var prompt: String
    var asnat: String?
    var youssef: String?
    var id: String { day }
    enum CodingKeys: String, CodingKey { case day, prompt, asnat, youssef, answers }
    init(day: String, prompt: String, asnat: String? = nil, youssef: String? = nil) {
        self.day = day; self.prompt = prompt; self.asnat = asnat; self.youssef = youssef
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(String.self, forKey: .day)
        prompt = try c.decode(String.self, forKey: .prompt)
        let nested = try? c.decodeIfPresent([String: String?].self, forKey: .answers)
        asnat = try c.decodeIfPresent(String.self, forKey: .asnat) ?? (nested?["asnat"] ?? nil)
        youssef = try c.decodeIfPresent(String.self, forKey: .youssef) ?? (nested?["youssef"] ?? nil)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(day, forKey: .day)
        try c.encode(prompt, forKey: .prompt)
        try c.encodeIfPresent(asnat, forKey: .asnat)
        try c.encodeIfPresent(youssef, forKey: .youssef)
    }
}
struct CustomPromptItem: Codable, Identifiable, Equatable {
    var id: String
    var text: String
    var by: String
    var createdAt: String?
}
struct DailyPromptAnswer: Codable, Equatable {
    var answered: Bool
    var answeredAt: String?
    var text: String?
}
struct DailyPromptState: Codable, Equatable {
    var day: String
    var prompt: String
    var customBy: String?
    var revealed: Bool
    var answers: [String: DailyPromptAnswer]
    var history: [DailyPromptHistoryItem]?
    var customQueue: [CustomPromptItem]?
}
struct DateIdeaRatings: Codable, Equatable {
    var asnat: Int?
    var youssef: Int?
}
struct DateIdea: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var category: String
    var note: String?
    var addedBy: String?
    var done: Bool
    var doneAt: String?
    var ratings: DateIdeaRatings?
    var createdAt: String?
    var updatedAt: String?
    var revision: String?
}
struct DateSpin: Codable, Equatable {
    var id: String?
    var ideaId: String?
    var title: String
    var category: String
    var note: String?
    var pickedBy: String
    var pickedAt: String?
}
struct VoiceNote: Codable, Identifiable, Equatable {
    var id: String
    var from: String
    var to: String
    var caption: String?
    var durationSec: Int
    var mime: String
    var createdAt: String
    var listenedBy: [String: String]?
}
struct MonthlyRecapHearts: Codable, Equatable {
    var me: Int
    var asechka: Int
    var total: Int
}
struct MonthlyRecapBestDay: Codable, Equatable, Identifiable {
    var id:String { day }
    var day: String
    var me: Int
    var asechka: Int
    var total: Int
}
struct MonthlyRecap: Codable, Equatable {
    var month: String
    var label: String
    var hearts: MonthlyRecapHearts
    var activeDays: Int
    var bothDays: Int
    var bestDay: MonthlyRecapBestDay?
    var promptDays: Int
    var loveNotes: Int
    var voiceNotes: Int
    var completedPlans: Int
    var completedDates: Int
}
enum PhotoCollection: String, Codable, CaseIterable, Identifiable {
    case memories, photography
    var id: String { rawValue }
    var title: String { self == .memories ? "Memories" : "Photography" }
}
enum PhotoSection: String, CaseIterable, Identifiable {
    case all, memories, photography
    var id: String { rawValue }
    var title: String { self == .all ? "All" : self == .memories ? "Memories" : "Photography" }
    var collection: PhotoCollection? { PhotoCollection(rawValue: rawValue) }
    var defaultCollection: PhotoCollection { collection ?? .memories }
    func includes(_ post: Post) -> Bool { post.isPhoto && (collection == nil || post.photoCollection == collection) }
}
struct Post: Codable, Identifiable, Equatable {
    var id: String
    var editKey: String?
    var editVersion: String?
    var date: String = ""
    var text: String?
    var caption: String?
    var collection: String?
    var note: String?
    var src: String?
    var author: String?
    var createdAt: String?
    var revision: String?
    var contentHash: String?
    var social: Conversation?
    var pending: Bool?
    var isPhoto: Bool { src != nil }
    var photoCollection: PhotoCollection { PhotoCollection(rawValue: collection ?? "") ?? .memories }
    var kind: String { isPhoto ? "photo" : "quote" }
    var key: String { "\(kind):\(id)" }
    var name: String { Self.name(author ?? "us") }
    static func name(_ actor: String) -> String { actor == "asnat" ? "Asnat" : actor == "youssef" ? "Youssef" : "Our little us" }
    var content: String { isPhoto ? caption ?? "" : text ?? "" }
    var imageURL: String {
        guard let src else { return "" }
        if src.hasPrefix("assets/photos/") {
            return "/api/together-photo?kind=memory&id=\(id)&v=\(revision ?? contentHash ?? id)"
        }
        return src
    }
    enum CodingKeys: String, CodingKey {
        case id, editKey, editVersion, date, text, caption, collection, note, src, author, createdAt, revision, contentHash, social, pending
    }
    init(id: String, date: String = "", text: String? = nil, src: String? = nil) {
        self.id=id; self.date=date; self.text=text; self.src=src
    }
    init(from decoder: Decoder) throws {
        if let string = try? decoder.singleValueContainer().decode(String.self) {
            self.init(id: UUID().uuidString.lowercased(), text: string); return
        }
        let c=try decoder.container(keyedBy: CodingKeys.self)
        self.init(id:try c.decodeIfPresent(String.self,forKey:.id) ?? c.decodeIfPresent(String.self,forKey:.editKey) ?? UUID().uuidString.lowercased())
        editKey=try c.decodeIfPresent(String.self,forKey:.editKey); editVersion=try c.decodeIfPresent(String.self,forKey:.editVersion)
        date=try c.decodeIfPresent(String.self,forKey:.date) ?? ""
        text=try c.decodeIfPresent(String.self,forKey:.text); caption=try c.decodeIfPresent(String.self,forKey:.caption)
        collection=try c.decodeIfPresent(String.self,forKey:.collection)
        note=try c.decodeIfPresent(String.self,forKey:.note); src=try c.decodeIfPresent(String.self,forKey:.src)
        author=try c.decodeIfPresent(String.self,forKey:.author); createdAt=try c.decodeIfPresent(String.self,forKey:.createdAt)
        revision=try c.decodeIfPresent(String.self,forKey:.revision); contentHash=try c.decodeIfPresent(String.self,forKey:.contentHash)
        social=try c.decodeIfPresent(Conversation.self,forKey:.social); pending=try c.decodeIfPresent(Bool.self,forKey:.pending)
    }
}
struct Memories: Codable {
    var version: Int = 1
    var quotes: [Post] = []
    var photos: [Post] = []
    var writable: Bool?
    var posts: [Post] {
        (quotes+photos).sorted { a,b in
            a.date == b.date ? (a.createdAt ?? "") > (b.createdAt ?? "") : a.date > b.date
        }
    }
}
struct PendingChange: Codable, Identifiable, Equatable {
    var id: String
    var path: String
    var body: Data
    var createdAt: String
    var error: String?
}
enum Projection {
    static func apply(_ pending: PendingChange, to memories: inout Memories) {
        guard pending.path == "/api/memories", let body=(try? JSONSerialization.jsonObject(with: pending.body)) as? [String:Any],
              let action=body["action"] as? String, let operation=body["operationId"] as? String else { return }
        let isPhoto=(body["kind"] as? String)=="photo" || action.hasSuffix("Photo")
        var values=isPhoto ? memories.photos : memories.quotes
        let id=body["id"] as? String ?? operation
        let found=values.firstIndex { $0.id==id || $0.editKey==id }
        if ["setLike","setReaction","addComment","removeComment"].contains(action) {
            guard let index=found,let actor=body["actor"] as? String else{return}
            var social=values[index].social ?? Conversation()
            if action=="setLike" { social.likes[actor]=body["liked"] as? Bool ?? false }
            if action=="setReaction" {
                let reaction=body["reaction"] as? String ?? ""
                if reaction.isEmpty { social.reactions.removeValue(forKey: actor) } else { social.reactions[actor]=reaction }
            }
            if action=="addComment", let text=body["text"] as? String,!social.comments.contains(where:{$0.id==operation}) {
                social.comments.append(Comment(id:operation,author:actor,text:text,createdAt:pending.createdAt))
            }
            if action=="removeComment" { social.comments.removeAll { $0.id==body["commentId"] as? String } }
            values[index].social=social; values[index].pending=true
        } else if action.hasPrefix("remove") {
            values.removeAll { $0.id==id || $0.editKey==id }
        } else {
            // An update is not a create: keep the unsent text in the outbox if the post disappeared.
            if action.hasPrefix("update"), found == nil { return }
            if let index = found, let expected = body["expectedVersion"] as? String,
               let current = values[index].editVersion, expected != current, !expected.hasPrefix("local:") { return }
            var post=found.map{values[$0]} ?? Post(id:operation)
            post.date=body["date"] as? String ?? post.date; post.pending=true
            if found==nil {post.author=body["author"] as? String;post.createdAt=pending.createdAt}
            if isPhoto {
                post.caption=body["caption"] as? String
                if let raw=body["collection"] as? String,let collection=PhotoCollection(rawValue:raw){post.collection=collection.rawValue}
                if body["photo"] != nil { post.src=photoPath(body) }
            } else {post.text=body["text"] as? String;post.note=body["note"] as? String}
            post.revision=operation;post.editVersion="local:"+operation
            if let index=found {values[index]=post}else{values.append(post)}
        }
        if isPhoto {memories.photos=values}else{memories.quotes=values}
    }
    static func photoPath(_ body:[String:Any])->String {
        let date=body["date"] as? String ?? "2000-01-01"
        return "assets/photos/\(date.prefix(4))/\(date.dropFirst(5).prefix(2))/\(body["operationId"] as? String ?? "").jpg"
    }
}
struct Song: Codable, Identifiable {
    var id: String { String(trackId)+":"+String(rank ?? 0) }
    var trackId: Int
    var title: String
    var artist: String
    var album: String?
    var artworkUrl: String?
    var trackUrl: String?
    var previewUrl: String?
    var rank: Int?
    var note: String?
    var actor: String?
    var updatedAt: String?
    var revision: String?
    var savedId: String?
    enum CodingKeys:String,CodingKey {case trackId,title,artist,album,artworkUrl,trackUrl,previewUrl,rank,note,actor,updatedAt,revision;case savedId="id"}
}
struct Wish: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var place: String?
    var note: String?
    var completed: Bool?
    var revision: String?
    var photoId: String?
}
struct Translation: Codable, Identifiable {
    var id: String { language }
    var language: String
    var text: String
    var pronunciation: String
    var backTranslation: String
    var note: String
}
