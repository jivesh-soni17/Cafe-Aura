import Foundation

@MainActor
final class AIChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var inputText: String = ""
    @Published var isThinking: Bool = false

    private let service: CafeService
    private var didInsertWelcome = false

    init(service: CafeService) {
        self.service = service
    }

    func ensureWelcomeMessage(from welcomeText: String) {
        guard !didInsertWelcome, !welcomeText.isEmpty else { return }
        didInsertWelcome = true
        messages.append(ChatMessage(isUser: false, text: welcomeText, suggestedItems: []))
    }

    func send(_ customText: String? = nil) async {
        let query = (customText ?? inputText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isThinking else { return }
        if customText == nil {
            inputText = ""
        }

        messages.append(ChatMessage(isUser: true, text: query, suggestedItems: []))
        isThinking = true

        do {
            let response = try await service.askAI(message: query, mode: "customer")
            messages.append(
                ChatMessage(
                    isUser: false,
                    text: response.reply,
                    suggestedItems: response.suggestedItems
                )
            )
        } catch {
            messages.append(
                ChatMessage(
                    isUser: false,
                    text: "AI backend unreachable: \(error.localizedDescription)",
                    suggestedItems: []
                )
            )
        }
        isThinking = false
    }
}
