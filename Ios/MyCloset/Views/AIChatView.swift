import SwiftUI

struct AIChatView: View {
    let chatRoomID: Int64?
    @Binding private var isTabBarHidden: Bool
    private let hidesTabBarOnAppear: Bool

    @State private var messages: [Message] = [.patriWelcome]
    @State private var draftMessage = ""
    @State private var activeRoom: Int64?
    @State private var isSending = false
    @State private var historyReady = false
    @State private var errorText: String?
    @State private var consentPrompt: String?
    @State private var hasConsented = false
    @State private var feedbackTrigger = 0

    init(
        chatRoomID: Int64? = nil,
        initialDraft: String = "",
        isTabBarHidden: Binding<Bool> = .constant(false),
        hidesTabBarOnAppear: Bool = false
    ) {
        _draftMessage = State(initialValue: initialDraft)
        self.chatRoomID = chatRoomID
        self._isTabBarHidden = isTabBarHidden
        self.hidesTabBarOnAppear = hidesTabBarOnAppear
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(messages) { message in
                        if message.id == messages.first?.id && !message.isUser {
                            WelcomeMessageBubble(
                                message: message,
                                showsSuggestions: messages.count == 1 && historyReady && !isSending
                            ) { suggestion in
                                prepareToSend(suggestion.title)
                            }
                            .id(message.id)
                            .messageTransition()
                        } else {
                            MessageBubble(message: message)
                                .id(message.id)
                                .messageTransition()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let errorText {
                        Text(errorText).font(.footnote).foregroundStyle(.secondary)
                        if !historyReady {
                            Button("다시 시도") { Task { await loadHistory() } }
                        }
                    } else if isSending || !historyReady {
                        ProgressView()
                    }
                    ChatInputBar(text: $draftMessage) { prepareToSend(draftMessage) }
                        .disabled(isSending || !historyReady)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
            }
            .onChange(of: messages.count) { _, _ in
                scrollToBottom(with: proxy)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .onAppear {
            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 0.22)) {
                    isTabBarHidden = hidesTabBarOnAppear
                }
            }
        }
        .onDisappear {
            guard hidesTabBarOnAppear else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                isTabBarHidden = false
            }
        }
        .fitLocalizedNavigationTitle("AI 패트리")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadHistory() }
        .alert("패트리와 대화하기", isPresented: Binding(
            get: { consentPrompt != nil }, set: { if !$0 { consentPrompt = nil } }
        ), presenting: consentPrompt) { prompt in
            Button("취소", role: .cancel) {}
            Button("동의하고 보내기") {
                hasConsented = true
                send(prompt)
            }
        } message: { _ in
            Text("답변을 만들기 위해 이 대화의 최근 메시지를 OpenAI에 보내고 대화 기록을 내 계정에 저장합니다.")
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.65), trigger: feedbackTrigger)
    }

    private func loadHistory() async {
        guard !historyReady else { return }
        errorText = nil
        do {
            if let chatRoomID {
                activeRoom = chatRoomID
                let history = try await PatriChatService.messages(in: chatRoomID)
                messages = [.patriWelcome] + history.map { Message(content: $0.content, isUser: $0.sender_type == "user") }
            }
            historyReady = true
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func prepareToSend(_ text: String) {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard historyReady, !isSending, !content.isEmpty else { return }
        guard content.utf16.count <= 1000 else {
            errorText = String(localized: "메시지는 1000자 이하로 입력해주세요.")
            return
        }
        if hasConsented { send(content) } else { consentPrompt = content }
    }

    private func send(_ content: String) {
        guard !isSending else { return }
        isSending = true
        errorText = nil
        feedbackTrigger += 1
        draftMessage = ""
        let outgoing = Message(content: content, isUser: true)
        messages.append(outgoing)
        Task {
            defer { isSending = false }
            do {
                let room: Int64
                if let activeRoom { room = activeRoom } else {
                    room = try await PatriChatService.createRoom(for: content)
                    activeRoom = room
                }
                let answer = try await PatriChatService.send(content, to: room)
                messages.append(Message(content: answer, isUser: false))
            } catch {
                messages.removeAll { $0.id == outgoing.id }
                draftMessage = content
                errorText = error.localizedDescription
            }
        }
    }

    private func scrollToBottom(with proxy: ScrollViewProxy) {
        guard let lastID = messages.last?.id else { return }

        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
            proxy.scrollTo(lastID, anchor: .bottom)
        }
    }
}

struct Message: Identifiable {
    let id = UUID()
    let content: String
    let isUser: Bool
    static let patriWelcome = Message(
        content: "안녕하세요! 저는 패션 전문 AI 패트리에요. 오늘 어떤 스타일을 완성해볼까요? 궁금하신 것을 편하게 물어보세요.",
        isUser: false
    )
}

private struct PatriSuggestion: Identifiable {
    let id = UUID()
    let iconName: String
    let title: String

    static let all: [PatriSuggestion] = [
        PatriSuggestion(
            iconName: "calendar",
            title: "내일 일정 맞춤 코디"
        ),
        PatriSuggestion(
            iconName: "lightbulb",
            title: "패션 상식 퀴즈"
        )
    ]
}

private struct PatriAmbientBackground: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.16))
                    .frame(width: 280, height: 280)
                    .blur(radius: 82)
                    .position(x: geometry.size.width * 0.18, y: geometry.size.height * 0.18)

                Circle()
                    .fill(Color.purple.opacity(0.16))
                    .frame(width: 320, height: 320)
                    .blur(radius: 92)
                    .position(x: geometry.size.width * 0.86, y: geometry.size.height * 0.42)
            }
        }
    }
}

private struct PatriAvatar: View {
    var size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [.blue.opacity(0.82), .purple.opacity(0.82)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Circle()
                .fill(.ultraThinMaterial)
                .padding(size * 0.08)

            LucideSymbol("sparkles", size: size * 0.36, color: .primary)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct MessageBubble: View {
    let message: Message

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if message.isUser {
                Spacer(minLength: 60)
            } else {
                PatriAvatar(size: 34)
            }

            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                if !message.content.isEmpty {
                    Text(message.content)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(message.isUser ? .white : .primary)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(message.isUser ? .trailing : .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .bubbleBackground(isUser: message.isUser)
                        .frame(
                            maxWidth: ChatBubbleLayout.maxBubbleWidth,
                            alignment: message.isUser ? .trailing : .leading
                        )
                }
            }
            .frame(
                maxWidth: ChatBubbleLayout.maxBubbleWidth,
                alignment: message.isUser ? .trailing : .leading
            )

            if !message.isUser {
                Spacer(minLength: 60)
            }
        }
        .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)
    }
}

private struct WelcomeMessageBubble: View {
    let message: Message
    let showsSuggestions: Bool
    var onSelect: (PatriSuggestion) -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            PatriAvatar(size: 34)

            VStack(alignment: .leading, spacing: 14) {
                Text(message.content)
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineSpacing(4)

                if showsSuggestions {
                    VStack(spacing: 8) {
                        ForEach(PatriSuggestion.all) { suggestion in
                            SuggestionRow(suggestion: suggestion) {
                                onSelect(suggestion)
                            }
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: ChatBubbleLayout.maxBubbleWidth, alignment: .leading)
            .bubbleBackground(isUser: false)

            Spacer(minLength: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SuggestionRow: View {
    let suggestion: PatriSuggestion
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                LucideSymbol(suggestion.iconName, size: 16, color: .secondary)
                    .frame(width: 22)

                Text(suggestion.title)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                LucideSymbol("arrow.up.circle", size: 18, color: .secondary)
            }
            .padding(16)
            .fitcommitCardStyle()
        }
        .buttonStyle(PressButtonStyle())
    }
}

private struct ChatInputBar: View {
    @Binding var text: String
    var onSend: () -> Void

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 10) {
            TextField("패트리에게 물어보기", text: $text, axis: .vertical)
                .font(.system(.body, design: .rounded))
                .lineLimit(1...4)
                .padding(.vertical, 12)
                .submitLabel(.send)
                .onSubmit {
                    guard canSend else { return }
                    onSend()
                }

            Button(action: onSend) {
                LucideSymbol("arrow.up.circle", size: 31, color: canSend ? .primary : .secondary)
            }
            .buttonStyle(PressButtonStyle())
            .disabled(!canSend)
            .opacity(canSend ? 1 : 0.48)
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial)
        .clipShape(Capsule(style: .continuous))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
        }
    }
}

private struct LucideSymbol: View {
    let name: String
    let size: CGFloat
    let color: Color

    init(_ name: String, size: CGFloat, color: Color) {
        self.name = name
        self.size = size
        self.color = color
    }

    var body: some View {
        Image(systemName: name)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: size, weight: .light, design: .rounded))
            .foregroundStyle(color, color.opacity(0.62))
    }
}

private enum ChatBubbleLayout {
    static let maxBubbleWidth: CGFloat = 300
}

private struct PressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.74), value: configuration.isPressed)
    }
}

private struct BubbleBackgroundModifier: ViewModifier {
    let isUser: Bool

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(isUser ? Color.blue.opacity(0.42) : Color.clear)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(
                                isUser ? Color.blue.opacity(0.34) : Color.primary.opacity(0.09),
                                lineWidth: 1
                            )
                    }
            }
    }
}

private extension View {
    func bubbleBackground(isUser: Bool) -> some View {
        modifier(BubbleBackgroundModifier(isUser: isUser))
    }

    func messageTransition() -> some View {
        transition(.asymmetric(
            insertion: .move(edge: .bottom).combined(with: .opacity),
            removal: .opacity
        ))
    }
}

#Preview {
    NavigationStack {
        AIChatView()
    }
}
