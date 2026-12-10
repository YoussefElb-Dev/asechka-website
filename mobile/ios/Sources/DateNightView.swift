import SwiftUI

struct DateIdeaSelection: Identifiable { var idea: DateIdea?; let id = UUID() }

struct DateNightSection: View {
    @EnvironmentObject private var universe: UniverseStore
    @State private var category = "all"
    @State private var editing: DateIdeaSelection? = nil

    static let categories: [(String, String)] = [
        ("all", "All"),
        ("movie", "🎬 Movie"),
        ("show", "📺 Show"),
        ("date", "🌙 Date"),
        ("food", "🍜 Food"),
        ("cozy", "🕯 Cozy"),
    ]

    static func label(for key: String) -> String {
        categories.first(where: { $0.0 == key })?.1 ?? key.capitalized
    }

    private var filtered: [DateIdea] {
        universe.dateIdeas
            .filter { category == "all" || $0.category == category }
            .sorted { (!$0.done && $1.done) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("DATE NIGHT & WATCHLIST").font(.system(size: 10, weight: .bold)).tracking(1.6).foregroundColor(Palette.purple)
                    Text("Tonight’s spinner & list").font(.title3.weight(.semibold))
                }
                Spacer()
                Button {
                    Touch.tap(true)
                    do { try universe.pickDateIdea(category: category); universe.showToast("Spinning tonight’s pick 🎲") }
                    catch { universe.error = error.localizedDescription }
                } label: {
                    Text("🎲 Spin")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Palette.purple, in: Capsule())
                        .foregroundColor(.white)
                }
                Button {
                    Touch.tap()
                    editing = DateIdeaSelection(idea: nil)
                } label: {
                    Image(systemName: "plus").font(.title3).frame(width: 36, height: 36)
                        .background(Palette.lavender, in: Circle())
                        .foregroundColor(Palette.purple)
                }
            }

            if let spin = universe.dateSpin {
                VStack(alignment: .leading, spacing: 4) {
                    Text("🎲 TONIGHT’S SPIN · BY \(Post.name(spin.pickedBy).uppercased())")
                        .font(.system(size: 10, weight: .bold)).tracking(1.3).foregroundColor(Palette.purple)
                    Text("\(Self.label(for: spin.category)) — “\(spin.title)”")
                        .font(.subheadline.weight(.semibold)).foregroundColor(Palette.ink)
                    if let note = spin.note, !note.isEmpty {
                        Text(note).font(.caption).foregroundColor(Palette.muted)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.lavender, in: RoundedRectangle(cornerRadius: 18))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.categories, id: \.0) { cat in
                        let active = category == cat.0
                        Button {
                            Touch.tap()
                            category = cat.0
                        } label: {
                            Text(cat.1)
                                .font(.system(size: 12, weight: active ? .semibold : .medium))
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .background(active ? Palette.purple : Color.white, in: Capsule())
                                .overlay(Capsule().stroke(Palette.purple.opacity(0.16), lineWidth: 1))
                                .foregroundColor(active ? .white : Palette.ink)
                        }
                    }
                }
            }

            if filtered.isEmpty {
                Text("Add movies, shows, food spots, or cozy date nights and tap Spin for tonight! ♡")
                    .font(.subheadline).foregroundColor(Palette.muted)
                    .card()
            } else {
                ForEach(filtered) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(Self.label(for: item.category)) · \(item.done ? "Done ♡" : "Up next")")
                                    .font(.caption.weight(.semibold)).foregroundColor(Palette.purple)
                                Text(item.title).font(.headline).foregroundColor(Palette.ink)
                            }
                            Spacer()
                            Menu {
                                Button(item.done ? "Move to up next" : "Mark done & rate ★") {
                                    do {
                                        try universe.saveDateIdea(id: item.id, title: item.title, category: item.category, note: item.note ?? "", done: !item.done)
                                        Touch.tap(true)
                                    } catch { universe.error = error.localizedDescription }
                                }
                                Button("Edit") { editing = DateIdeaSelection(idea: item) }
                                Button("Remove", role: .destructive) {
                                    do { try universe.removeDateIdea(item.id); Touch.tap() }
                                    catch { universe.error = error.localizedDescription }
                                }
                            } label: {
                                Image(systemName: "ellipsis").frame(width: 36, height: 36)
                            }
                        }
                        if let note = item.note, !note.isEmpty {
                            Text(note).font(.subheadline).foregroundColor(Palette.muted)
                        }
                        if item.done {
                            VStack(alignment: .leading, spacing: 6) {
                                ratingRow(item: item, who: "asnat", current: item.ratings?.asnat ?? 0)
                                ratingRow(item: item, who: "youssef", current: item.ratings?.youssef ?? 0)
                            }
                        }
                    }
                    .card()
                }
            }
        }
        .sheet(item: $editing) { sel in DateIdeaEditor(original: sel.idea) }
    }

    private func ratingRow(item: DateIdea, who: String, current: Int) -> some View {
        HStack(spacing: 4) {
            Text("\(Post.name(who)):").font(.caption.weight(.medium)).foregroundColor(Palette.muted).frame(width: 60, alignment: .leading)
            ForEach(1...5, id: \.self) { star in
                Button {
                    Touch.tap()
                    do {
                        try universe.saveDateIdea(id: item.id, title: item.title, category: item.category, note: item.note ?? "", done: true, ratings: [who: star])
                    } catch { universe.error = error.localizedDescription }
                } label: {
                    Text("★").font(.subheadline).foregroundColor(star <= current ? Color.orange : Palette.muted.opacity(0.35))
                }
            }
        }
    }
}

struct DateIdeaEditor: View {
    @EnvironmentObject private var universe: UniverseStore
    @Environment(\.dismiss) private var dismiss
    var original: DateIdea?
    @State private var title = ""
    @State private var category = "date"
    @State private var note = ""
    @State private var done = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Date or watch idea") {
                    TextField("e.g. Studio Ghibli marathon, ramen night…", text: $title)
                    Picker("Category", selection: $category) {
                        Text("🎬 Movie").tag("movie")
                        Text("📺 Show").tag("show")
                        Text("🌙 Date").tag("date")
                        Text("🍜 Food").tag("food")
                        Text("🕯 Cozy").tag("cozy")
                    }
                    TextField("Optional note or vibe", text: $note, axis: .vertical).lineLimit(2...6)
                }
                Section {
                    Toggle("We already did this", isOn: $done)
                }
            }
            .navigationTitle(original == nil ? "New date idea" : "Edit date idea")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try universe.saveDateIdea(id: original?.id, title: title, category: category, note: note, done: done)
                            Touch.tap(true)
                            dismiss()
                        } catch { universe.error = error.localizedDescription }
                    }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let original {
                    title = original.title
                    category = original.category
                    note = original.note ?? ""
                    done = original.done
                }
            }
        }
    }
}
