#if DEBUG
import UIKit

extension UniverseStore {
    func seedOfflinePreview() {
        let day = HeartLedger.day()
        let rect = CGRect(x: 0, y: 0, width: 320, height: 240)
        let image = UIGraphicsImageRenderer(bounds: rect).jpegData(withCompressionQuality: 0.8) { canvas in
            UIColor.systemIndigo.setFill(); canvas.fill(rect)
            UIColor.systemYellow.setFill()
            canvas.cgContext.fillEllipse(in: CGRect(x: 110, y: 70, width: 100, height: 100))
        }
        try? vault.write("image:/fixture-photo.jpg", image)
        let quote = Post(id: "fixture-quote", date: day, text: "Test flight")
        var photo = Post(id: "fixture-photo", date: day, src: "/fixture-photo.jpg")
        photo.caption = "Sun over the test field"
        memories = Memories(quotes: [quote], photos: [photo], writable: true)
        let books: [String: [String: Any]] = [
            "journal": ["writable": true, "jokes": []],
            "keepsakes": ["writable": true,
                "since": ["id":"since", "startedAt":"2024-04-08T12:00:00Z", "startedTalkingAt":"2024-03-12"],
                "letters": [["id":"fixture-letter", "title":"Test day", "text":"The test flight landed."]]],
            "together": ["bucketList": [], "dailyPrompt": ["day":day, "prompt":"What would you draw?", "revealed":false, "answers":[:]] as [String:Any]]
        ]
        for (key, value) in books {
            try? vault.write("snapshot:/api/" + key, JSONSerialization.data(withJSONObject: value))
        }
    }
}
#endif
