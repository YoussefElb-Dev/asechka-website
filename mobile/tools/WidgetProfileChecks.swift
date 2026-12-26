import Foundation

// Exercise the actual parser without booting a simulator for this signing fix.
@main enum WidgetProfileChecks {
    static func main() throws {
        let renamed="group.app.asechka.ios.EXAMPLETEAM"
        let cases:[([String],[String])] = [
            ([renamed,"group.unrelated.other",renamed,"group.app.asechka.*"],[renamed]),
            (["group.TEAM.app.asechka.shared"],["group.TEAM.app.asechka.shared"]),
            (["group.app.asechka.shared"],["group.app.asechka.shared"]),
            (["group.unrelated.other","group.app.asechka.*"],[])
        ]
        var checked=0
        for (groups,expected) in cases {
            let profile:[String:Any] = ["Entitlements":["com.apple.security.application-groups":groups]]
            for format in [PropertyListSerialization.PropertyListFormat.xml,.binary] {
                let plist=try PropertyListSerialization.data(fromPropertyList:profile,format:format,options:0)
                precondition(WidgetSnapshot.provisionedGroups(in:plist)==expected,"Incorrect provisioned widget groups")
                checked += 1
                if format == .xml {
                    let wrapped=Data([48,130,1,0])+plist+Data([0,1,2])
                    precondition(WidgetSnapshot.provisionedGroups(in:wrapped)==expected,"CMS-wrapped profile not recognised")
                    checked += 1
                }
            }
        }
        precondition(WidgetSnapshot.provisionedGroups(in:Data("invalid profile".utf8)).isEmpty)
        let canonical = WidgetSnapshot.group
        let phoneOnly = "group.app.asechka.aaa"
        let widgetOnly = "group.app.asechka.ios.widgets.EXAMPLETEAM"
        func candidates(_ phone: [String]?, _ widget: [String]?) -> [String] {
            WidgetSnapshot.groupCandidates(phoneID: "app.asechka.ios.EXAMPLETEAM", phone: phone, widget: widget)
        }
        precondition(candidates(nil, nil) == [canonical, renamed])
        precondition(candidates([canonical, renamed], [renamed, canonical]) == [canonical, renamed])
        precondition(candidates([phoneOnly, renamed], [widgetOnly, renamed]) == [renamed])
        precondition(candidates([canonical], [widgetOnly]).isEmpty)
        precondition(candidates([canonical], []).isEmpty)
        precondition(candidates(["group.unrelated"], ["group.unrelated"]).isEmpty)
        precondition(candidates([renamed], nil).contains(renamed))
        precondition(WidgetSnapshot.preview.saved > 0)
        print("PASS paired profiles, stripped group, mismatched groups, missing profiles and local preview")
        try checkBackgrounds()
        print("PASS: \(checked+1) widget profile checks, including the renamed group observed on the iPhone.")
    }

    // The two closures model separate phone and extension sandboxes. The only
    // information visible to the reader is what the phone actually published.
    static func checkBackgrounds() throws {
        let key = WidgetSnapshot.photoReceipt(kind: 4, revision: 2, build: "70")
        precondition(key != WidgetSnapshot.photoReceipt(kind: 5, revision: 2, build: "70"))
        precondition(key != WidgetSnapshot.photoReceipt(kind: 4, revision: 3, build: "70"))
        precondition(key != WidgetSnapshot.photoReceipt(kind: 4, revision: 2, build: "71"))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let shared = Data([1, 2, 3]), custom = Data([4, 5, 6])
        var images = ["all": shared, "4": custom]
        let style = WidgetStyleConfig(dim: 0.23, revision: 8, frames: [
            "all": WidgetPhotoFrame(scale: 1.5, offsetX: 0.25, offsetY: -0.2),
            "4": WidgetPhotoFrame(scale: 2.5, offsetX: -0.5, offsetY: 0.4)
        ])
        func publish() throws {
            try WidgetSnapshot.publishBackgrounds(to: directory, style: style) {
                images[WidgetSnapshot.frameKey(for: $0)]
            }
        }
        func read(_ kind: Int) throws -> WidgetSnapshot.Backdrop {
            let bytes = try Data(contentsOf: directory.appendingPathComponent("widget-style.json"))
            let loaded = try JSONDecoder().decode(WidgetStyleConfig.self, from: bytes)
            return WidgetSnapshot.resolveBackdrop(kind: kind, style: loaded) { target in
                try? Data(contentsOf: directory.appendingPathComponent(WidgetSnapshot.backgroundFilename(for: target)))
            }
        }
        try publish()
        for kind in 0..<10 {
            let result = try read(kind)
            precondition(result.data == (kind == 4 ? custom : shared))
            precondition(result.frame == style.frames[kind == 4 ? "4" : "all"] && result.dim == style.dim)
        }
        images.removeValue(forKey: "4")
        try publish()
        let restored = try read(4)
        precondition(restored.data == shared && restored.frame == style.frames["all"])
        images.removeAll()
        try publish()
        let cleared = try read(4)
        precondition(cleared.data == nil && cleared.frame == WidgetPhotoFrame())
        print("PASS widget photo sharing, custom framing, fallback and removal across all ten kinds")
    }
}
