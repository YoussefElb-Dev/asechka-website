import SwiftUI

enum CozyGameKind: String, Identifiable, CaseIterable {
    case memory, quiz, wordle
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .memory: return "🖼️"
        case .quiz: return "💭"
        case .wordle: return "🟩"
        }
    }
    var title: String {
        switch self {
        case .memory: return "Photo Memory Match"
        case .quiz: return "How Well Do You Know Us?"
        case .wordle: return "Wordle Duel"
        }
    }
    var subtitle: String {
        switch self {
        case .memory: return "Flip & match pairs from our own saved photos"
        case .quiz: return "Trivia built from our quotes, vocab & songs"
        case .wordle: return "Solve today’s couple word or set a secret 5-letter word"
        }
    }
}

struct CozyGamesSection: View {
    @ObservedObject var store: GamesStore
    @EnvironmentObject private var universe: UniverseStore
    @State private var activeCozy: CozyGameKind? = nil
    @AppStorage("cozy-memory-best") private var memoryBest = 0
    @AppStorage("cozy-quiz-best") private var quizBest = 0
    @AppStorage("cozy-wordle-wins") private var wordleWins = 0

    private var scoreboard: (asnat: Int, youssef: Int, ties: Int, total: Int) {
        var a = 0, y = 0, t = 0
        for r in store.rooms where r.finished {
            if r.winner.string == "draw" { t += 1 }
            else if let idx = r.winner.int, r.players.indices.contains(idx) {
                if r.players[idx].actor == "asnat" { a += 1 } else { y += 1 }
            }
        }
        return (a, y, t, a + y + t)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            let sb = scoreboard
            VStack(alignment: .leading, spacing: 8) {
                Text("OUR SCOREBOARD & STATS").font(.caption2.bold()).tracking(1.6).foregroundColor(GamesPalette.lilac)
                HStack(spacing: 12) {
                    statPill(value: "\(sb.asnat)", label: "Asnat wins")
                    statPill(value: "\(sb.youssef)", label: "Youssef wins")
                    statPill(value: "\(sb.ties)", label: "Ties")
                }
                HStack(spacing: 12) {
                    statPill(value: memoryBest > 0 ? "\(memoryBest)m" : "—", label: "Best memory")
                    statPill(value: quizBest > 0 ? "\(quizBest)" : "—", label: "Best quiz")
                    statPill(value: "\(wordleWins)", label: "Wordle wins")
                }
            }.gamesPanel()

            Text("Cozy mini-games made from us.").font(.title3.bold())
            ForEach(CozyGameKind.allCases) { kind in
                Button {
                    Touch.tap()
                    activeCozy = kind
                } label: {
                    HStack(spacing: 12) {
                        Text(kind.icon).font(.title2).frame(width: 40, height: 40).background(GamesPalette.inset, in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(kind.title).font(.headline).foregroundColor(GamesPalette.ink)
                            Text(kind.subtitle).font(.caption).foregroundColor(GamesPalette.muted)
                        }
                        Spacer()
                        Image(systemName: "play.circle.fill").font(.title2).foregroundColor(GamesPalette.lilac)
                    }.gamesPanel()
                }.buttonStyle(.plain)
            }
        }
        .sheet(item: $activeCozy) { kind in
            NavigationStack {
                Group {
                    switch kind {
                    case .memory: PhotoMemoryMatchView()
                    case .quiz: KnowUsQuizView()
                    case .wordle: WordleDuelView()
                    }
                }
                .navigationTitle(kind.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { activeCozy = nil } }
                }
            }
        }
    }

    private func statPill(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).foregroundColor(GamesPalette.lilac)
            Text(label).font(.caption2).foregroundColor(GamesPalette.muted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(GamesPalette.background, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct MemoryCardItem: Identifiable {
    let id = UUID()
    let key: String
    let imageSource: String?
    let symbol: String
    var open = false
    var matched = false
}

private struct PhotoMemoryMatchView: View {
    @EnvironmentObject private var universe: UniverseStore
    @AppStorage("cozy-memory-best") private var memoryBest = 0
    @State private var cards: [MemoryCardItem] = []
    @State private var flipped: [Int] = []
    @State private var moves = 0
    @State private var locked = false

    private var matchedPairs: Int { cards.filter(\.matched).count / 2 }
    private var totalPairs: Int { cards.count / 2 }

    private func setup() {
        let icons = ["♡", "✦", "🌙", "☕", "🎧", "📷", "💌", "🍓"]
        let photos = universe.memories.photos.filter { !$0.imageURL.isEmpty }.shuffled()
        var seeds: [(String, String?, String)] = []
        if photos.count >= 4 {
            for p in photos.prefix(6) {
                seeds.append((p.id, p.imageURL, "♡"))
            }
        } else {
            for i in 0..<6 {
                seeds.append(("i\(i)", nil, icons[i]))
            }
        }
        cards = (seeds + seeds).shuffled().map { MemoryCardItem(key: $0.0, imageSource: $0.1, symbol: $0.2) }
        flipped = []
        moves = 0
        locked = false
    }

    private func tap(_ index: Int) {
        guard !locked, !cards[index].open, !cards[index].matched else { return }
        Touch.tap()
        cards[index].open = true
        flipped.append(index)
        if flipped.count == 2 {
            moves += 1
            let a = flipped[0], b = flipped[1]
            if cards[a].key == cards[b].key {
                cards[a].matched = true
                cards[b].matched = true
                flipped = []
                Touch.tap(true)
                if matchedPairs == totalPairs && (memoryBest == 0 || moves < memoryBest) {
                    memoryBest = moves
                }
            } else {
                locked = true
                Task {
                    try? await Task.sleep(nanoseconds: 650_000_000)
                    cards[a].open = false
                    cards[b].open = false
                    flipped = []
                    locked = false
                }
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text(matchedPairs == totalPairs && totalPairs > 0 ? "Matched all \(totalPairs) pairs in \(moves) moves! ♡" : "Pairs: \(matchedPairs)/\(totalPairs) · Moves: \(moves)")
                        .font(.subheadline.weight(.semibold)).foregroundColor(Palette.purple)
                    Spacer()
                    Button("New round") { setup() }.font(.caption.weight(.semibold))
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(cards.indices, id: \.self) { idx in
                        let card = cards[idx]
                        Button { tap(idx) } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 16)
                                    .fill(card.open || card.matched ? Color.white : Palette.lavender)
                                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(card.matched ? GamesPalette.mint : Palette.purple.opacity(0.2), lineWidth: card.matched ? 2 : 1))
                                if card.open || card.matched {
                                    if let src = card.imageSource {
                                        CachedPhoto(source: src, living: false)
                                            .aspectRatio(1, contentMode: .fill)
                                            .clipShape(RoundedRectangle(cornerRadius: 14))
                                            .padding(3)
                                    } else {
                                        Text(card.symbol).font(.largeTitle)
                                    }
                                } else {
                                    Text("♡").font(.title2).foregroundColor(Palette.purple)
                                }
                            }
                            .aspectRatio(1, contentMode: .fit)
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(20)
        }
        .background(Palette.background)
        .onAppear { if cards.isEmpty { setup() } }
    }
}

private struct QuizQuestion: Identifiable {
    let id = UUID()
    let prompt: String
    let choices: [String]
    let answer: String
}

private struct KnowUsQuizView: View {
    @EnvironmentObject private var universe: UniverseStore
    @AppStorage("cozy-quiz-best") private var quizBest = 0
    @State private var questions: [QuizQuestion] = []
    @State private var index = 0
    @State private var score = 0
    @State private var picked: String? = nil

    private func buildQuiz() {
        var pool: [QuizQuestion] = []
        for q in universe.memories.quotes where (q.text ?? "").count > 10 && (q.author == "asnat" || q.author == "youssef") {
            let snippet = String((q.text ?? "").prefix(110))
            pool.append(QuizQuestion(prompt: "Who wrote this quote?\n“\(snippet)”", choices: ["Asnat", "Youssef"], answer: Post.name(q.author ?? "")))
        }
        if let jokes = universe.journal["jokes"] as? [[String: Any]], jokes.count >= 3 {
            let meanings = jokes.compactMap { $0["meaning"] as? String }.filter { !$0.isEmpty }
            for j in jokes.shuffled().prefix(4) {
                if let title = j["title"] as? String, let meaning = j["meaning"] as? String, !title.isEmpty, !meaning.isEmpty {
                    let distractors = meanings.filter { $0 != meaning }.shuffled().prefix(2)
                    let choices = ([meaning] + distractors).shuffled()
                    pool.append(QuizQuestion(prompt: "What does our secret phrase “\(title)” mean?", choices: choices, answer: meaning))
                }
            }
        }
        if universe.songs.count >= 3 {
            let artists = Array(Set(universe.songs.map(\.artist)))
            for s in universe.songs.shuffled().prefix(3) {
                let distractors = artists.filter { $0 != s.artist }.shuffled().prefix(2)
                if distractors.count >= 1 {
                    pool.append(QuizQuestion(prompt: "Who sings “\(s.title)” from our Top 10 soundtrack?", choices: ([s.artist] + distractors).shuffled(), answer: s.artist))
                }
            }
        }
        if pool.isEmpty {
            pool = [
                QuizQuestion(prompt: "When did our little story officially begin?", choices: ["October 16", "September 16", "November 16"], answer: "October 16"),
                QuizQuestion(prompt: "When is Asnat’s birthday?", choices: ["August 5", "January 25", "May 8"], answer: "August 5"),
                QuizQuestion(prompt: "When is Youssef’s birthday?", choices: ["January 25", "August 5", "December 12"], answer: "January 25"),
            ]
        }
        questions = Array(pool.shuffled().prefix(6))
        index = 0; score = 0; picked = nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if index >= questions.count && !questions.isEmpty {
                    VStack(spacing: 14) {
                        Text("Final Score: \(score) / \(questions.count) ♡").font(.title2.bold()).foregroundColor(Palette.purple)
                        Text(score == questions.count ? "Soulmates confirmed!" : "Play again to beat your best!").foregroundColor(Palette.muted)
                        Button("Play again") { buildQuiz() }.primary()
                    }.frame(maxWidth: .infinity).card()
                } else if let q = questions.indices.contains(index) ? questions[index] : nil {
                    Text("Question \(index + 1) of \(questions.count) · Score \(score)").font(.caption.weight(.bold)).foregroundColor(Palette.purple)
                    Text(q.prompt).font(.headline).foregroundColor(Palette.ink).card()
                    ForEach(q.choices, id: \.self) { choice in
                        let isPicked = picked == choice
                        let isCorrect = choice == q.answer
                        Button {
                            guard picked == nil else { return }
                            picked = choice
                            if isCorrect {
                                score += 1
                                if score > quizBest { quizBest = score }
                                Touch.tap(true)
                            } else {
                                Touch.tap()
                            }
                        } label: {
                            HStack {
                                Text(choice).font(.subheadline).foregroundColor(Palette.ink).multilineTextAlignment(.leading)
                                Spacer()
                                if picked != nil && isCorrect { Image(systemName: "checkmark.circle.fill").foregroundColor(GamesPalette.mint) }
                                else if isPicked && !isCorrect { Image(systemName: "xmark.circle.fill").foregroundColor(GamesPalette.rose) }
                            }
                            .padding(14).frame(maxWidth: .infinity)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(picked != nil && isCorrect ? GamesPalette.mint : Palette.lavender, lineWidth: 1.5))
                        }.buttonStyle(.plain)
                    }
                    if picked != nil {
                        Button("Next →") {
                            index += 1
                            picked = nil
                        }.primary()
                    }
                }
            }.padding(20)
        }
        .background(Palette.background)
        .onAppear { if questions.isEmpty { buildQuiz() } }
    }
}

private struct WordleDuelView: View {
    private static let words = ["HEART", "SWEET", "STARS", "BLOOM", "HONEY", "SMILE", "DREAM", "LAUGH", "SPARK", "MAGIC", "PEACH", "LILAC", "CLOUD", "MUSIC", "LIGHT", "CHARM", "ANGEL", "DANCE", "PEACE", "BLISS", "ADORE", "TRULY", "YOURS"]
    @AppStorage("cozy-wordle-wins") private var wordleWins = 0
    @State private var target = "HEART"
    @State private var guesses: [String] = []
    @State private var draft = ""
    @State private var customWord = ""
    @State private var settingCustom = false
    @State private var status = "Guess today’s 5-letter couple word!"

    private var solved: Bool { guesses.contains(target) }
    private var finished: Bool { solved || guesses.count >= 6 }

    private func startDaily() {
        let day = HeartLedger.day()
        let hash = day.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        target = Self.words[hash % Self.words.count]
        guesses = []; draft = ""; status = "Guess today’s 5-letter couple word!"
    }

    private func tileColor(guess: String, pos: Int) -> Color {
        let gChars = Array(guess)
        let tChars = Array(target)
        guard pos < gChars.count, pos < tChars.count else { return Palette.lavender }
        if gChars[pos] == tChars[pos] { return GamesPalette.mint }
        if tChars.contains(gChars[pos]) { return Color.orange.opacity(0.85) }
        return Palette.muted.opacity(0.45)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text(status).font(.subheadline.weight(.semibold)).foregroundColor(Palette.purple)
                    Spacer()
                    Button(settingCustom ? "Cancel" : "Set secret") { settingCustom.toggle() }.font(.caption.weight(.semibold))
                }
                if settingCustom {
                    HStack {
                        SecureField("5-letter word", text: $customWord).textFieldStyle(.roundedBorder).textInputAutocapitalization(.characters)
                        Button("Start") {
                            let clean = customWord.uppercased().filter(\.isLetter)
                            if clean.count == 5 {
                                target = clean; guesses = []; draft = ""; customWord = ""; settingCustom = false
                                status = "Pass the phone to guess your secret word!"
                            }
                        }.primary()
                    }
                }
                VStack(spacing: 8) {
                    ForEach(0..<6, id: \.self) { row in
                        let word = row < guesses.count ? guesses[row] : ""
                        let chars = Array(word)
                        HStack(spacing: 8) {
                            ForEach(0..<5, id: \.self) { col in
                                let ch = col < chars.count ? String(chars[col]) : ""
                                Text(ch)
                                    .font(.title2.bold())
                                    .frame(width: 48, height: 48)
                                    .background(word.isEmpty ? Color.white : tileColor(guess: word, pos: col), in: RoundedRectangle(cornerRadius: 12))
                                    .foregroundColor(word.isEmpty ? Palette.ink : .white)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.lavender, lineWidth: 1.5))
                            }
                        }
                    }
                }
                if !finished {
                    HStack(spacing: 10) {
                        TextField("5-letter guess", text: $draft)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                        Button("Guess") {
                            let clean = draft.uppercased().filter(\.isLetter)
                            guard clean.count == 5 else { status = "Enter a 5-letter word."; return }
                            guesses.append(clean)
                            draft = ""
                            if clean == target {
                                wordleWins += 1
                                status = "You got it in \(guesses.count)/6! ♡"
                                Touch.tap(true)
                            } else if guesses.count >= 6 {
                                status = "The word was \(target) ♡"
                                Touch.tap()
                            } else {
                                status = "\(6 - guesses.count) tries left"
                                Touch.tap()
                            }
                        }.primary()
                    }
                } else {
                    Button("Play new random word") {
                        target = Self.words.randomElement() ?? "HEART"
                        guesses = []; draft = ""; status = "New 5-letter couple word ready!"
                    }.primary()
                }
            }.padding(20)
        }
        .background(Palette.background)
        .onAppear { if guesses.isEmpty { startDaily() } }
    }
}
