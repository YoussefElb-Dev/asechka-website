import Foundation

extension DailyPromptState {
    mutating func protectAnswers(for viewer: String) {
        revealed = revealed && answers["youssef"]?.text != nil && answers["asnat"]?.text != nil
        if !revealed {
            for key in ["asnat", "youssef"] where key != viewer { answers[key]?.text = nil }
        }
    }

    mutating func project(_ body: [String:Any], createdAt: String, viewer: String) {
        guard let who = body["actor"] as? String else { return }
        switch body["action"] as? String {
        case "answerPrompt":
            guard !revealed, day == body["day"] as? String else { return }
            // Only the server can confirm the pair and supply both texts.
            answers[who] = DailyPromptAnswer(answered: true, answeredAt: createdAt,
                text: who == viewer ? body["text"] as? String : nil)
        case "addCustomPrompt":
            guard let id = body["operationId"] as? String, let text = body["text"] as? String,
                  customQueue?.contains(where: { $0.id == id }) != true else { return }
            let item = CustomPromptItem(id: id, text: text, by: who, createdAt: createdAt)
            customQueue = (customQueue ?? []) + [item]
        case "removeCustomPrompt":
            if let id = body["id"] as? String { customQueue?.removeAll { $0.id == id } }
        default: break
        }
    }
}
