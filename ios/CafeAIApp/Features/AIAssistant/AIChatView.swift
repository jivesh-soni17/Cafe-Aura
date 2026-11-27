import SwiftUI

struct AIChatView: View {
    @StateObject private var viewModel: AIChatViewModel
    @StateObject private var voice = VoiceAssistantManager()
    @ObservedObject var cartStore: CartStore
    @ObservedObject var configStore: AppConfigStore
    @ObservedObject var themeStore: ThemeStore

    @State private var pulseMic = false

    init(
        service: CafeService,
        cartStore: CartStore,
        configStore: AppConfigStore,
        themeStore: ThemeStore = .shared
    ) {
        _viewModel = StateObject(wrappedValue: AIChatViewModel(service: service))
        self.cartStore = cartStore
        self.configStore = configStore
        self.themeStore = themeStore
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if !configStore.customerAIPrompts.isEmpty {
                            quickPromptBar
                        }
                        ForEach(viewModel.messages) { msg in
                            ChatBubbleView(
                                message: msg,
                                formatPrice: configStore.formatPrice,
                                onSpeak: { voice.speak(msg.text, localeIdentifier: themeStore.voiceLocale) },
                                onAddSuggested: { items in
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                                        cartStore.addSuggested(items)
                                    }
                                }
                            )
                            .id(msg.id)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        if viewModel.isThinking {
                            HStack {
                                ProgressView()
                                Text("Checking live menu...")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal)
                        }
                    }
                    .padding()
                }
                .onChange(of: viewModel.messages.count) { _ in
                    if let last = viewModel.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        if !last.isUser && themeStore.autoSpeakReplies {
                            voice.speak(last.text, localeIdentifier: themeStore.voiceLocale)
                        }
                    }
                }
            }

            if voice.isListening {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .foregroundStyle(.red)
                    Text(voice.transcript.isEmpty ? "Listening... speak your order" : voice.transcript)
                        .font(.caption.weight(.medium))
                        .lineLimit(2)
                    Spacer()
                    Button("Done") {
                        voice.stopListening(deliverFinal: true) { spoken in
                            Task { await sendVoiceQuery(spoken) }
                        }
                    }
                    .font(.caption.bold())
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.red.opacity(0.1))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let voiceErr = voice.errorMessage {
                Text(voiceErr)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
                    .padding(.vertical, 4)
            }

            Divider()

            HStack(spacing: 10) {
                Button {
                    voice.toggleListening(localeIdentifier: themeStore.voiceLocale) { spoken in
                        Task { await sendVoiceQuery(spoken) }
                    }
                } label: {
                    ZStack {
                        if voice.isListening {
                            Circle()
                                .stroke(Color.red.opacity(0.45), lineWidth: 3)
                                .frame(width: 42, height: 42)
                                .scaleEffect(pulseMic ? 1.25 : 0.95)
                                .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulseMic)
                        }
                        Image(systemName: voice.isListening ? "mic.fill" : "mic.circle.fill")
                            .font(.title2)
                            .foregroundStyle(voice.isListening ? .red : Color.accentColor)
                    }
                }
                .accessibilityLabel("Voice Assistant Microphone")

                TextField("Ask or speak to Voice AI...", text: $viewModel.inputText)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.send)
                    .onSubmit {
                        Task { await viewModel.send() }
                    }

                if voice.isSpeaking {
                    Button {
                        voice.stopSpeaking()
                    } label: {
                        Image(systemName: "speaker.slash.fill")
                            .font(.title3)
                            .foregroundStyle(.orange)
                    }
                    .accessibilityLabel("Stop speaking")
                }

                Button {
                    Task { await viewModel.send() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .disabled(viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isThinking)
            }
            .padding()
            .background(Color(.systemBackground))
        }
        .background(Color(.systemGroupedBackground))
        .onChange(of: voice.isListening) { listening in
            pulseMic = listening
        }
        .task {
            if !configStore.isLoaded {
                await configStore.load()
            }
            viewModel.ensureWelcomeMessage(from: configStore.customerAIWelcome)
        }
        .onChange(of: configStore.customerAIWelcome) { newWelcome in
            viewModel.ensureWelcomeMessage(from: newWelcome)
        }
    }

    private func sendVoiceQuery(_ spoken: String) async {
        FirebaseManager.shared.logEvent("voice_ai_query", parameters: ["length": spoken.count])
        await viewModel.send(spoken)
    }

    private var quickPromptBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(configStore.customerAIPrompts) { item in
                    Button(item.label) {
                        Task { await viewModel.send(item.prompt) }
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.accentColor.opacity(0.12))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())
                }
            }
        }
    }
}

private struct ChatBubbleView: View {
    let message: ChatMessage
    let formatPrice: (Double) -> String
    let onSpeak: () -> Void
    let onAddSuggested: ([AISuggestedItem]) -> Void

    var body: some View {
        VStack(alignment: message.isUser ? .trailing : .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 6) {
                Text(message.text)
                    .font(.subheadline)
                    .padding(12)
                    .background(message.isUser ? Color.accentColor : Color(.secondarySystemGroupedBackground))
                    .foregroundStyle(message.isUser ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: 295, alignment: message.isUser ? .trailing : .leading)

                if !message.isUser {
                    Button(action: onSpeak) {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.caption)
                            .padding(6)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("Speak response")
                }
            }

            if !message.suggestedItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(message.suggestedItems) { item in
                        HStack {
                            Text("\(item.name) • \(formatPrice(item.price))")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Button("+ Add") {
                                onAddSuggested([item])
                            }
                            .font(.caption.weight(.bold))
                            .buttonStyle(.bordered)
                        }
                    }

                    if message.suggestedItems.count > 1 {
                        Button("Add All to Cart") {
                            onAddSuggested(message.suggestedItems)
                        }
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(10)
                .frame(maxWidth: 290)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)
    }
}
