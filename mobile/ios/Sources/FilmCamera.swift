import SwiftUI
import AVFoundation
import UIKit

struct FilmShot: Decodable, Identifiable {
    let id: String; let actor: String; let createdAt: String
    var caption: String?; var reactions: [String:String]?
}
struct FilmRoll: Decodable, Identifiable {
    let id: String; let title: String; let actor: String; let createdAt: String
    let developedAt: String?; let shots: [FilmShot]
    var capacity: Int?; var sundayReady: Bool?; var canDevelopEarly: Bool?
    var rollCapacity: Int { capacity ?? (shots.count > 8 ? 24 : 8) }
}
struct FilmCollection: Decodable { let rolls: [FilmRoll]; let writable: Bool; var rollSize: Int? }

struct FilmView: View {
    @EnvironmentObject private var universe: UniverseStore
    @Environment(\.dismiss) private var dismiss
    @State private var rolls: [FilmRoll] = []
    @State private var writable = false
    @State private var busy = false
    @State private var title = ""
    @State private var message = "Connecting our shared camera…"
    @State private var camera = false
    @State private var cameraNotice: String?
    @State private var album: FilmRoll?
    @State private var pending: Data?
    @State private var createID = UUID().uuidString.lowercased()
    @State private var discard = false
    @State private var confirmEarlyDevelop = false
    private var current: FilmRoll? { rolls.first { $0.developedAt == nil } }
    private var activeCap: Int { current?.rollCapacity ?? 8 }
    var body: some View {
        NavigationStack {
            ScrollView { VStack(alignment: .leading, spacing: 22) {
                Text("8 moments.\nA Sunday surprise.").font(.custom("Manrope-Bold", size: 33))
                Text("One camera for both of us. No previews. No retakes. Fill 8 frames together — or auto-develop Sunday at 8 PM Eastern.").foregroundColor(Palette.muted)
                cameraCard
                Text(message).font(.subheadline).foregroundColor(Palette.purple).accessibilityIdentifier("film-status")
                if pending != nil {
                    Button("Retry saving our sealed shot") { Task { await retry() } }.primary().disabled(busy)
                    Button("Discard unsent shot", role: .destructive) { discard = true }.disabled(busy)
                }
                Text("OUR DEVELOPED ROLLS").font(.caption.weight(.semibold)).tracking(2).foregroundColor(Palette.purple)
                if rolls.allSatisfy({ $0.developedAt == nil }) { Text("Your first developed roll will live here.").foregroundColor(Palette.muted) }
                ForEach(rolls.reversed().filter { $0.developedAt != nil }) { roll in
                    Button { album = roll; Touch.tap() } label: {
                        HStack { VStack(alignment: .leading, spacing: 7) { Text(roll.title).font(.headline); Text("\(roll.shots.count) moments · " + String((roll.developedAt ?? "").prefix(10))).font(.caption).foregroundColor(Palette.muted) }; Spacer(); Image(systemName: "arrow.up.right") }.foregroundColor(Palette.ink).card()
                    }.buttonStyle(.plain)
                }
            }.padding(22) }.background(Palette.background)
            .navigationTitle("Our disposable camera").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }; ToolbarItem(placement: .primaryAction) { Button { Task { await refresh() } } label: { Image(systemName: "arrow.clockwise") }.disabled(busy).accessibilityLabel("Refresh camera") } }
        }
        .sheet(isPresented: $camera) {
            NavigationStack {
                NativeFilmCamera { bytes, caption in
                    camera = false
                    Task { await capture(bytes, caption: caption) }
                }
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Keep this moment")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { camera = false } } }
            }
        }
        .sheet(item: $album) { FilmAlbumView(roll: $0, changed: { await refresh() }) }
        .alert("Our disposable camera", isPresented: Binding(get: { cameraNotice != nil }, set: { if !$0 { cameraNotice = nil } })) {
            Button("OK", role: .cancel) { cameraNotice = nil }
        } message: { Text(cameraNotice ?? "") }
        .confirmationDialog("Discard this unsent shot? A saved server copy, if any, stays on the roll.", isPresented: $discard, titleVisibility: .visible) { Button("Discard local copy", role: .destructive) { universe.vault.remove("film-pending"); pending = nil; Task { await refresh() } }; Button("Keep it", role: .cancel) {} }
        .confirmationDialog("Develop this roll early?", isPresented: $confirmEarlyDevelop, titleVisibility: .visible) {
            Button("Develop now ✦") {
                if let roll = current {
                    Task { await mutate(["action":"develop", "rollId":roll.id, "actor":universe.actor, "early":true, "operationId":UUID().uuidString.lowercased()]) }
                }
            }
            Button("Keep shooting", role: .cancel) {}
        } message: {
            Text("Reveal all \(current?.shots.count ?? 0) kept moments right now and open a fresh 8-shot roll?")
        }
        .task {
            pending = universe.vault.read("film-pending")
            await refresh()
            while !Task.isCancelled { do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }; await refresh() }
        }
    }
    private var cameraCard: some View {
        VStack(spacing: 18) {
            HStack { Text("ASECHKA / \(activeCap)").font(.caption.weight(.bold)).tracking(2); Spacer(); Circle().fill(Color(red: 0.7, green: 0.4, blue: 0.55)).frame(width: 10, height: 10) }
            HStack {
                Image(systemName: "viewfinder").font(.system(size: 36)).foregroundColor(Palette.purple)
                Spacer()
                Button(action: openCamera) {
                    ZStack { Circle().fill(Color(red: 0.31, green: 0.27, blue: 0.37)).frame(width: 128, height: 128); Circle().stroke(Color.white.opacity(0.15), lineWidth: 12).frame(width: 95, height: 95); Image(systemName: "sparkle").font(.system(size: 34)).foregroundColor(Palette.lavender) }
                        .contentShape(Circle())
                }.buttonStyle(.plain).accessibilityLabel("Open camera").accessibilityHint("Take a secret photo for our roll").accessibilityIdentifier("film.camera.open")
                Spacer()
                VStack { Text("LEFT").font(.caption2); Text(String(format: "%02d", max(0, activeCap - (current?.shots.count ?? 0)))).font(.system(size: 28, weight: .medium, design: .monospaced)) }.padding(10).background(Palette.ink, in: RoundedRectangle(cornerRadius: 10)).foregroundColor(.white)
            }
            Text(current?.title ?? "Our next little adventure").font(.title3.weight(.semibold))
            if let roll = current {
                let cap = roll.rollCapacity
                Text("\(roll.shots.count) of \(cap) · Asnat \(roll.shots.filter { $0.actor == "asnat" }.count) · Youssef \(roll.shots.filter { $0.actor == "youssef" }.count)").font(.caption).foregroundColor(Palette.muted)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: min(cap, 8)), spacing: 6) {
                    ForEach(0..<cap, id: \.self) { index in
                        Text(index < roll.shots.count ? "♡" : String(index + 1))
                            .font(.caption2).frame(maxWidth: .infinity, minHeight: 29)
                            .background(index < roll.shots.count ? Palette.purple : .white.opacity(0.7), in: RoundedRectangle(cornerRadius: 5))
                            .foregroundColor(index < roll.shots.count ? .white : Palette.muted)
                    }
                }
                if roll.shots.count >= cap {
                    Button("Develop our \(roll.shots.count) moments ✦") { Task { await mutate(["action":"develop", "rollId":roll.id, "actor":universe.actor, "operationId":UUID().uuidString.lowercased()]) } }.primary().disabled(busy || !writable)
                } else {
                    Button(action: openCamera) { Label("Take a secret photo", systemImage: "camera.fill").frame(maxWidth: .infinity).primary() }.disabled(busy || !writable || pending != nil).accessibilityIdentifier("film.camera.take")
                    if roll.shots.count >= 1 {
                        Button(roll.sundayReady == true ? "Sunday drop ready · Develop now ✦" : "Develop early (\(roll.shots.count) \(roll.shots.count == 1 ? "shot" : "shots")) ✦") {
                            confirmEarlyDevelop = true
                        }.font(.subheadline.weight(.semibold)).foregroundColor(Palette.purple).disabled(busy || !writable)
                    }
                }
            } else {
                TextField("Name our next roll", text: $title).textFieldStyle(.roundedBorder)
                Button("Load a fresh 8-shot roll ↗") { Task { if await mutate(["action":"create", "title":title, "actor":universe.actor, "operationId":createID]) { title = ""; createID = UUID().uuidString.lowercased() } } }.primary().disabled(busy || !writable || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.count > 80 || pending != nil)
            }
            Text("Shooting as \(universe.name). Pictures stay sealed until developed (8 shots, Sunday 8 PM ET, or Develop early).").font(.caption).foregroundColor(Palette.muted)
        }.padding(22).background(Palette.lavender, in: RoundedRectangle(cornerRadius: 28)).overlay(RoundedRectangle(cornerRadius: 28).stroke(Palette.purple.opacity(0.12), lineWidth: 1))
    }
    private func openCamera() {
        if busy { cameraNotice = "Our camera is saving. Give it a moment, then try again." }
        else if pending != nil { cameraNotice = "Your last photo is sealed on this phone. Retry saving it before taking another." }
        else if !writable { cameraNotice = "Reconnect our shared camera using Refresh, then try again." }
        else if let roll = current {
            if roll.shots.count >= roll.rollCapacity { cameraNotice = "This roll is full. Develop our moments before loading a fresh roll." }
            else { camera = true; Touch.tap() }
        } else { cameraNotice = "Name and load a fresh roll below before taking your first photo." }
    }
    @MainActor private func refresh() async {
        guard !busy else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--film-preview") {
            let date = "2026-11-02T20:00:00Z"
            let frames = (0..<8).map { FilmShot(id: "fixture-\($0)", actor: $0 % 2 == 0 ? "asnat" : "youssef", createdAt: date, caption: "A little surprise, kept for you. ♡", reactions: ["asnat":"", "youssef":""]) }
            rolls = [FilmRoll(id: "current", title: "Our ordinary November", actor: "asnat", createdAt: date, developedAt: nil, shots: Array(frames.prefix(5)), capacity: 8), FilmRoll(id: "album", title: "A weekend in little pieces", actor: "youssef", createdAt: date, developedAt: date, shots: frames, capacity: 8)]
            writable = ProcessInfo.processInfo.arguments.contains("--film-capture-preview"); message = "Preview · 5 of 8 moments kept."; return
        }
        #endif
        do { let bytes = try await universe.request("/api/camera"); let collection = try JSONDecoder().decode(FilmCollection.self, from: bytes); rolls = collection.rolls; writable = collection.writable; try? universe.vault.write("film-collection", bytes); try? universe.vault.write("snapshot:/api/camera", bytes); universe.restore(); if pending == nil { message = "Connected. Our ordinary, extraordinary life. ♡" } }
        catch { if rolls.isEmpty, let saved = universe.vault.read("film-collection"), let collection = try? JSONDecoder().decode(FilmCollection.self, from: saved) { rolls = collection.rolls }; writable = false; message = error.localizedDescription }
    }
    @MainActor @discardableResult private func mutate(_ body: [String:Any]) async -> Bool {
        guard !busy else { return false }; busy = true; defer { busy = false }
        do { let bytes = try await universe.request("/api/camera", body: JSONSerialization.data(withJSONObject: body)); let collection = try JSONDecoder().decode(FilmCollection.self, from: bytes); rolls = collection.rolls; writable = collection.writable; try? universe.vault.write("film-collection", bytes); try? universe.vault.write("snapshot:/api/camera", bytes); universe.restore(); message = body["action"] as? String == "develop" ? "Developed. Open our roll together below. ♡" : "Saved for both of us. ♡"; Touch.tap(true); return true }
        catch { message = error.localizedDescription; return false }
    }
    @MainActor private func capture(_ bytes: Data, caption: String) async {
        guard let roll = current else { return }
        busy = true
        do { let photo = try await Task.detached { try ComposerView.preparePhoto(bytes) }.value; let body: [String:Any] = ["action":"capture", "rollId":roll.id, "actor":universe.actor, "operationId":UUID().uuidString.lowercased(), "caption":String(caption.prefix(240)), "photo":"data:image/jpeg;base64," + photo.base64EncodedString()]; let encoded = try JSONSerialization.data(withJSONObject: body); try universe.vault.write("film-pending", encoded); pending = encoded; busy = false; await retry() }
        catch { busy = false; message = error.localizedDescription }
    }
    @MainActor private func retry() async {
        guard let pending, let body = (try? JSONSerialization.jsonObject(with: pending)) as? [String:Any] else { return }
        if await mutate(body) { self.pending = nil; universe.vault.remove("film-pending"); message = "A moment kept. You’ll see it when we develop the roll. ♡" }
    }
}

struct FilmAlbumView: View {
    @EnvironmentObject private var universe: UniverseStore
    @Environment(\.dismiss) private var dismiss
    let roll: FilmRoll
    var changed: () async -> Void
    @State private var index = 0
    @State private var image: UIImage?
    @State private var rawBytes: Data?
    @State private var message = ""
    @State private var reactions: [String:String] = [:]
    @State private var savedReactions: [String:[String:String]] = [:]
    @State private var busy = false
    @State private var savedToPhotos = Set<String>()
    private var safeIndex: Int { roll.shots.isEmpty ? 0 : min(max(index, 0), roll.shots.count - 1) }
    private var shot: FilmShot? { roll.shots.isEmpty ? nil : roll.shots[safeIndex] }
    private func reactionText(_ key: String) -> String { guard let value = reactions[key], !value.isEmpty else { return "—" }; return value }
    var body: some View {
        NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 18) {
            if let shot {
                Text("FRAME \(safeIndex + 1) / \(roll.shots.count)").font(.caption.weight(.semibold)).tracking(2).foregroundColor(Palette.purple)
                if let image { Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 16)) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
                Text("From \(shot.actor == "asnat" ? "Asnat" : "Youssef") · \(String(shot.createdAt.prefix(10)))").font(.caption).foregroundColor(Palette.muted)
                if let caption = shot.caption, !caption.isEmpty { Text(caption).font(.title3) }
                HStack { ForEach(["♡", "😂", "🥹", "✨"], id: \.self) { reaction in Button(reaction) { Touch.tap(); Task { await react(reaction) } }.font(.title2).frame(minWidth: 48, minHeight: 48).background(reactions[universe.actor] == reaction ? Palette.lavender : .white, in: RoundedRectangle(cornerRadius: 12)).disabled(busy) } }
                Text("Asnat \(reactionText("asnat")) · Youssef \(reactionText("youssef"))").font(.caption).foregroundColor(Palette.purple)
                if let bytes = rawBytes {
                    Button(savedToPhotos.contains(shot.id) ? "Saved to Photos ♡" : "Save to our Photos timeline ♡") {
                        saveToMemories(shot: shot, bytes: bytes)
                    }.font(.subheadline.weight(.semibold)).foregroundColor(Palette.purple).disabled(savedToPhotos.contains(shot.id))
                }
                if !message.isEmpty { Text(message).font(.caption).foregroundColor(Palette.purple) }
                HStack { Button("← Previous") { index = max(0, safeIndex - 1); Touch.tap() }.disabled(safeIndex == 0); Spacer(); Button("Next moment →") { index = min(roll.shots.count - 1, safeIndex + 1); Touch.tap() }.disabled(safeIndex >= roll.shots.count - 1) }.padding(.vertical, 12)
            } else {
                Text("No moments found on this roll yet.").foregroundColor(Palette.muted)
            }
        }.padding(22) }.simultaneousGesture(DragGesture(minimumDistance: 36).onEnded { value in
            let dx = value.translation.width, dy = value.translation.height
            guard abs(dx) > abs(dy) * 1.4 && abs(dx) > 48 else { return }
            if dx < 0 && safeIndex < roll.shots.count - 1 { index = safeIndex + 1; Touch.tap() }
            else if dx > 0 && safeIndex > 0 { index = safeIndex - 1; Touch.tap() }
        }).background(Palette.background).navigationTitle(roll.title).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
        .task(id: shot?.id ?? "") {
            guard let shot else { return }
            image = nil; rawBytes = nil; reactions = savedReactions[shot.id] ?? shot.reactions ?? [:]; message = ""
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--film-preview"), let path = Bundle.main.path(forResource: "cats-cuddle", ofType: "jpg", inDirectory: "default") { image = UIImage(contentsOfFile: path); return }
            #endif
            do { let bytes = try await universe.request("/api/camera?photo=" + shot.id); guard !Task.isCancelled else { return }; rawBytes = bytes; image = UIImage(data: bytes); try? universe.vault.write("film-photo:" + shot.id, bytes) } catch { if let bytes = universe.vault.read("film-photo:" + shot.id) { rawBytes = bytes; image = UIImage(data: bytes) }; message = error.localizedDescription }
        }
    }
    private func saveToMemories(shot: FilmShot, bytes: Data) {
        let date = String(shot.createdAt.prefix(10))
        let body: [String:Any] = [
            "action": "addPhoto",
            "date": date.count == 10 ? date : HeartLedger.day(),
            "author": shot.actor,
            "caption": (shot.caption?.isEmpty == false ? shot.caption! : "From film roll: \(roll.title)"),
            "collection": "memories",
            "photo": "data:image/jpeg;base64," + bytes.base64EncodedString()
        ]
        do { try universe.enqueue("/api/memories", body); savedToPhotos.insert(shot.id); message = "Saved to our Photos timeline ♡"; Touch.tap(true) }
        catch { message = error.localizedDescription }
    }
    @MainActor private func react(_ reaction: String) async {
        guard let shot else { return }
        busy = true; defer { busy = false }; let id = shot.id
        do { let body: [String:Any] = ["action":"react", "actor":universe.actor, "rollId":roll.id, "shotId":id, "reaction":reactions[universe.actor] == reaction ? "" : reaction, "operationId":UUID().uuidString.lowercased()]; let bytes = try await universe.request("/api/camera", body: JSONSerialization.data(withJSONObject: body)); let collection = try JSONDecoder().decode(FilmCollection.self, from: bytes); let saved = collection.rolls.first { $0.id == roll.id }?.shots.first { $0.id == id }?.reactions ?? [:]; savedReactions[id] = saved; if self.shot?.id == id { reactions = saved }; await changed() } catch { message = error.localizedDescription }
    }
}

struct NativeFilmCamera: UIViewControllerRepresentable {
    var captured: (Data, String) -> Void
    func makeUIViewController(context: Context) -> FilmCaptureController { FilmCaptureController(captured: captured) }
    func updateUIViewController(_ uiViewController: FilmCaptureController, context: Context) {}
}
final class FilmCaptureController: UIViewController, AVCapturePhotoCaptureDelegate {
    let captureSession = AVCaptureSession()
    let output = AVCapturePhotoOutput()
    let queue = DispatchQueue(label: "app.asechka.film-camera")
    let caption = UITextField()
    let shutter = UIButton(type: .system)
    let flip = UIButton(type: .system)
    let status = UILabel()
    var preview: AVCaptureVideoPreviewLayer?
    var captured: (Data, String) -> Void
    var facing: AVCaptureDevice.Position = .back
    var captionAtCapture = ""
    init(captured: @escaping (Data, String) -> Void) { self.captured = captured; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = UIColor(red: 0.12, green: 0.10, blue: 0.16, alpha: 1)
        caption.placeholder = "A note for later · optional"; caption.borderStyle = .roundedRect; caption.backgroundColor = .white; caption.textColor = .black; caption.returnKeyType = .done; caption.accessibilityLabel = "A note for later"; caption.spellCheckingType = .yes; caption.autocorrectionType = .yes
        shutter.setTitle("Keep this moment ●", for: .normal); shutter.backgroundColor = UIColor(red: 0.48, green: 0.38, blue: 0.65, alpha: 1); shutter.setTitleColor(.white, for: .normal); shutter.layer.cornerRadius = 16; shutter.addTarget(self, action: #selector(take), for: .touchUpInside); shutter.isEnabled = false
        flip.setTitle("Flip camera ↻", for: .normal); flip.setTitleColor(.white, for: .normal); flip.addTarget(self, action: #selector(switchCamera), for: .touchUpInside)
        status.text = "No previews. Keep a little surprise."; status.textColor = .white; status.font = .systemFont(ofSize: 13); status.numberOfLines = 0; status.textAlignment = .center
        for item in [caption, shutter, flip, status] { view.addSubview(item) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--film-capture-preview") {
            status.text = "Camera controls preview · no photo will be taken."
            flip.isEnabled = false
            return
        }
        #endif
        switch AVCaptureDevice.authorizationStatus(for: .video) { case .authorized: start(); case .notDetermined: AVCaptureDevice.requestAccess(for: .video) { allowed in DispatchQueue.main.async { if allowed { self.start() } else { self.status.text = "Allow camera access in Settings to keep a moment." } } }; default: status.text = "Allow camera access in Settings to keep a moment." }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews(); let width = view.bounds.width, bottom = view.bounds.height - view.safeAreaInsets.bottom
        preview?.frame = CGRect(x: 0, y: 0, width: width, height: max(80, bottom - 210))
        caption.frame = CGRect(x: 20, y: bottom - 195, width: width - 40, height: 44)
        shutter.frame = CGRect(x: 20, y: bottom - 137, width: width - 40, height: 52)
        flip.frame = CGRect(x: 20, y: bottom - 79, width: width - 40, height: 40)
        status.frame = CGRect(x: 20, y: bottom - 38, width: width - 40, height: 35)
    }
    func start() {
        let layer = AVCaptureVideoPreviewLayer(session: captureSession); layer.videoGravity = .resizeAspectFill; view.layer.insertSublayer(layer, at: 0); preview = layer; view.setNeedsLayout()
        queue.async { [weak self] in guard let self else { return }; self.configure(); self.captureSession.startRunning() }
    }
    func configure() {
        captureSession.beginConfiguration(); captureSession.sessionPreset = .photo
        for input in captureSession.inputs { captureSession.removeInput(input) }
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: facing), let input = try? AVCaptureDeviceInput(device: device), captureSession.canAddInput(input) {
            captureSession.addInput(input); if captureSession.outputs.isEmpty && captureSession.canAddOutput(output) { captureSession.addOutput(output) }
            captureSession.commitConfiguration(); DispatchQueue.main.async { self.shutter.isEnabled = true }
        } else { captureSession.commitConfiguration(); DispatchQueue.main.async { self.status.text = "This device doesn’t have an available camera."; self.shutter.isEnabled = false } }
    }
    @objc func take() {
        caption.resignFirstResponder(); captionAtCapture = String((caption.text ?? "").prefix(240)); shutter.isEnabled = false; flip.isEnabled = false
        if let connection = output.connection(with: .video), connection.isVideoOrientationSupported { connection.videoOrientation = .portrait }
        output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
    }
    @objc func switchCamera() { shutter.isEnabled = false; facing = facing == .back ? .front : .back; queue.async { [weak self] in self?.configure() } }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let bytes = error == nil ? photo.fileDataRepresentation() : nil
        let note = captionAtCapture
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let bytes else {
                self.status.text = "Couldn’t capture this frame. Try again."
                self.shutter.isEnabled = true
                self.flip.isEnabled = true
                return
            }
            self.captured(bytes, note)
        }
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); queue.async { [weak self] in self?.captureSession.stopRunning() } }
}
