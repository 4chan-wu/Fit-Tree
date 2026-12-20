import SwiftUI
import PhotosUI
import AVFoundation
import EventKit

struct AIChatView: View {
    let chatRoomID: Int64?
    @Binding private var isTabBarHidden: Bool
    private let hidesTabBarOnAppear: Bool

    @Environment(\.locale) private var locale
    @State private var reviews = PatriReviewStore()
    @State private var messages: [Message] = [.patriWelcome]
    @State private var draftMessage = ""
    @State private var activeRoom: Int64?
    @State private var isSending = false
    @State private var historyReady = false
    @State private var errorText: String?
    @State private var consentPrompt: String?
    @State private var hasConsented = false
    @State private var photo: Data?
    @State private var picked: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var showLibrary = false
    @State private var showCamera = false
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
                                showsSuggestions: messages.count == 1 && draftMessage.isEmpty && historyReady && !isSending && photo == nil && !loadingPhoto
                            ) { suggestion in
                                prepareToSend(AppLanguage.text(suggestion.title, locale: locale))
                            }
                            .id(message.id)
                            .messageTransition()
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                MessageBubble(message: message)
                                if let card = message.card {
                                    PatriReplyCard(card: card, interactive: message.id == messages.last?.id
                                                   && draftMessage.isEmpty && photo == nil && !loadingPhoto
                                                   && historyReady && !isSending, select: prepareToSend)
                                }
                                if message.isReply && message.serverID > 0 {
                                    PatriReplyActions(messageID: message.serverID, store: reviews)
                                        .padding(.leading, 44)
                                }
                            }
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
                    } else if isSending || !historyReady || loadingPhoto {
                        ProgressView()
                    }
                    if let photo {
                        HStack {
                            DataPreview(data: photo, edge: 76) { image in
                                if let image { Image(uiImage: image).resizable().scaledToFit() }
                            }.frame(width: 76, height: 76)
                            Button("사진 제거") { self.photo = nil }.frame(minHeight: 44)
                            Spacer()
                        }.disabled(loadingPhoto)
                    }
                    ChatInputBar(text: $draftMessage, hasPhoto: photo != nil,
                                 camera: openCamera, library: { showLibrary = true }) {
                        prepareToSend(draftMessage)
                    }.disabled(isSending || !historyReady || loadingPhoto)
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
        .background(FitcommitDesign.canvas.ignoresSafeArea())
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
        .photosPicker(isPresented: $showLibrary, selection: $picked, matching: .images)
        .task(id: picked) {
            guard let item = picked else { return }
            loadingPhoto = true
            let data = try? await item.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            let source = await Task.detached { data.flatMap { UIImage(data: $0) } }.value
            await preparePhoto(source)
            guard !Task.isCancelled else { return }
            picked = nil
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraImagePicker { image in
                showCamera = false
                loadingPhoto = true
                Task { await preparePhoto(image) }
            }.ignoresSafeArea()
        }
        .alert("패트리와 대화하기", isPresented: Binding(
            get: { consentPrompt != nil }, set: { if !$0 { consentPrompt = nil } }
        ), presenting: consentPrompt) { prompt in
            Button("취소", role: .cancel) {}
            Button("동의하고 보내기") {
                hasConsented = true
                send(prompt)
            }
        } message: { _ in
            if photo != nil {
                Text("선택한 사진과 질문, 최근 일반 대화, 생성된 답변을 OpenAI에서 분석과 안전 확인에 사용합니다. 대화와 코디는 Supabase에 저장하지만 첨부 사진은 저장하지 않습니다. 개인정보가 없는 옷 사진만 보내 주세요.")
            } else {
                Text("대화와 코디는 Supabase에 저장합니다. 자유 질문에 답하고 안전성을 확인하기 위해 질문과 최근 일반 대화, 생성된 답변을 OpenAI에서 처리합니다. 평가·신고는 선택이며 OpenAI로 보내지 않습니다.")
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.65), trigger: feedbackTrigger)
    }

    private func openCamera() {
        Task {
            guard UIImagePickerController.isSourceTypeAvailable(.camera),
                  await AVCaptureDevice.requestAccess(for: .video) else {
                errorText = String(localized: "카메라를 사용할 수 없어요. 기기 설정에서 카메라 권한을 확인해주세요.")
                return
            }
            showCamera = true
        }
    }

    private func preparePhoto(_ image: UIImage?) async {
        defer { loadingPhoto = false }
        guard let resized = await image?.downsampledInBackground(maxPixelSize: 768),
              let jpeg = await resized.jpegDataInBackground(compressionQuality: 0.78),
              jpeg.count <= 525_000 else {
            errorText = String(localized: "사진을 불러오지 못했어요. 다른 사진을 골라주세요.")
            return
        }
        guard !Task.isCancelled else { return }
        errorText = nil
        photo = jpeg
    }

    private func loadHistory() async {
        guard !historyReady else { return }
        errorText = nil
        do {
            if let chatRoomID {
                activeRoom = chatRoomID
                let history = try await PatriChatService.messages(in: chatRoomID)
                guard !Task.isCancelled else { return }
                reviews.restore(history)
                messages = [.patriWelcome] + history.map {
                    Message(content: $0.content, isUser: $0.sender_type == "user", serverID: $0.id,
                            card: $0.patri, isReply: $0.sender_type == "assistant")
                }
            }
            historyReady = true
        } catch {
            guard !Task.isCancelled else { return }
            errorText = error.localizedDescription
        }
    }

    private func prepareToSend(_ text: String) {
        var content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard historyReady, !isSending, !loadingPhoto else { return }
        if content.isEmpty && photo != nil { content = String(localized: "사진 속 옷에 어울리는 코디를 추천해줘.") }
        guard !content.isEmpty else { return }
        guard content.utf16.count <= 1000 else {
            errorText = String(localized: "메시지는 1000자 이하로 입력해주세요.")
            return
        }
        if hasConsented && photo == nil { send(content) } else { consentPrompt = content }
    }

    private func send(_ content: String) {
        guard !isSending else { return }
        isSending = true
        errorText = nil
        feedbackTrigger += 1
        draftMessage = ""
        let attachment = photo
        photo = nil
        let previous = messages.last?.serverID ?? 0
        let owner = AuthenticationManager.shared.currentUserID
        let outgoing = Message(content: content, isUser: true, photo: attachment)
        messages.append(outgoing)
        Task {
            defer { isSending = false }
            do {
                let room: Int64
                if let activeRoom { room = activeRoom } else {
                    room = try await PatriChatService.createRoom()
                    activeRoom = room
                }
                let answer = try await PatriChatService.send(content, to: room, previous: previous, image: attachment)
                if let card = answer.patri, card.saved == true, let owner {
                    let signature = ([card.occasion, card.style] + card.items.compactMap(\.id)).joined(separator: "|")
                    UserDefaults.standard.set(signature, forKey: "home.outfit.\(owner)")
                }
                messages.append(Message(content: answer.ai_message, isUser: false, serverID: answer.id, card: answer.patri, isReply: true))
            } catch {
                messages.removeAll { $0.id == outgoing.id }
                photo = attachment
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
    var photo: Data? = nil
    var serverID: Int64 = 0
    var card: PatriChatService.Card? = nil
    var isReply = false
    static let patriWelcome = Message(
        content: "안녕하세요! 저는 패션 전문 AI 패트리에요. 오늘 어떤 스타일을 완성해볼까요? 궁금하신 것을 편하게 물어보세요.",
        isUser: false
    )
}

private struct PatriSuggestion: Identifiable {
    let id = UUID()
    let iconName: String
    let title: String

    @MainActor static var all: [PatriSuggestion] {
        var result = [PatriSuggestion(iconName: "tshirt", title: "내 옷장으로 코디")]
        if let owner = AuthenticationManager.shared.currentUserID {
            for hint in PatriHints.current(owner) {
                result.append(PatriSuggestion(iconName: hint.icon, title: hint.title))
            }
        }
        result.append(PatriSuggestion(iconName: "calendar", title: "내일 일정 맞춤 코디"))
        result.append(PatriSuggestion(iconName: "lightbulb", title: "패션 상식 퀴즈"))
        return result
    }
}

// Only broad categories from the already connected home panels stay in memory.
@MainActor enum PatriHints {
    struct Hint {
        let owner: String
        let icon: String
        let title: String
        let time = Date()
    }
    private static var weather: Hint?
    private static var event: Hint?

    static func updateWeather(_ result: HomeWeather, owner: String?) {
        guard let owner else { return }
        let title = (result.rainChance ?? 0) >= 60 ? "비 오는 날 코디" :
            result.feelsLike <= 12 ? "쌀쌀한 날 코디" : result.feelsLike >= 26 ? "더운 날 코디" : nil
        weather = title.map { Hint(owner: owner, icon: "cloud.sun", title: $0) }
    }

    static func updateEvents(_ titles: [String], owner: String?) {
        event = nil
        guard let owner else { return }
        for title in titles {
            let text = title.lowercased()
            if ["회의", "면접", "출근", "meeting", "interview"].contains(where: { text.contains($0) }) {
                event = Hint(owner: owner, icon: "briefcase", title: "출근 코디")
            } else if ["수업", "강의", "학교", "class", "lecture"].contains(where: { text.contains($0) }) {
                event = Hint(owner: owner, icon: "graduationcap", title: "학교 코디")
            }
            if event != nil { return }
        }
    }

    static func current(_ owner: String) -> [Hint] {
        let defaults = UserDefaults.standard
        let calendarOn = defaults.bool(forKey: AccountStorage.calendarConnectionKey(userID: owner))
            && EKEventStore.authorizationStatus(for: .event) == .fullAccess
        let weatherOn = defaults.object(forKey: AccountStorage.weatherConnectionKey(userID: owner)) as? Bool ?? true
        return [calendarOn ? event : nil, weatherOn ? weather : nil].compactMap { $0 }.filter {
            $0.owner == owner && Calendar.current.isDateInToday($0.time) && $0.time.timeIntervalSinceNow > -3600
        }
    }
}

private struct PatriReplyCard: View {
    let card: PatriChatService.Card
    let interactive: Bool
    let select: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !card.items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(card.items, id: \.id) { item in
                            VStack(spacing: 6) {
                                OutfitPhoto(item: item)
                                Text(item.displayName ?? item.mainCategory)
                                    .font(.caption.weight(.medium)).lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }.frame(width: 84)
                        }
                    }.padding(10)
                }.fitSurfaceCard()
            }
            if interactive {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 240 : 126), spacing: 8)], spacing: 8) {
                    ForEach(card.choices, id: \.self) { choice in
                        Button { select(choice) } label: {
                            Text(choice).font(.subheadline.weight(.semibold))
                                .foregroundStyle(FitcommitDesign.cardTitle)
                                .padding(.horizontal, 6).padding(.vertical, 8)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(FitcommitDesign.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                        }.buttonStyle(PressButtonStyle())
                    }
                }
            }
        }.padding(.leading, 50)
    }
}

private struct PatriAvatar: View {
    let size: CGFloat

    var body: some View {
        Image("FittreeLoginMark")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

private struct MessageBubble: View {
    let message: Message

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if message.isUser {
                Spacer(minLength: 24)
            } else {
                PatriAvatar(size: 40)
            }

            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                DataPreview(data: message.photo, edge: 210) { image in
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxWidth: 190, maxHeight: 210)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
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
                Spacer(minLength: 24)
            }
        }
        .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)
    }
}

private struct WelcomeMessageBubble: View {
    let message: Message
    @Environment(\.locale) private var locale
    let showsSuggestions: Bool
    var onSelect: (PatriSuggestion) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            PatriAvatar(size: 50)

            VStack(alignment: .leading, spacing: 14) {
                Text(AppLanguage.text(message.content, locale: locale))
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

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SuggestionRow: View {
    @Environment(\.locale) private var locale
    let suggestion: PatriSuggestion
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                LucideSymbol(suggestion.iconName, size: 16, color: FitcommitDesign.cardTitle)
                    .frame(width: 22)

                Text(AppLanguage.text(suggestion.title, locale: locale))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                LucideSymbol("arrow.up.circle", size: 18, color: FitcommitDesign.cardTitle)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: 48)
            .background(FitcommitDesign.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressButtonStyle())
    }
}

private struct ChatInputBar: View {
    @Binding var text: String
    let hasPhoto: Bool
    let camera: () -> Void
    let library: () -> Void
    var onSend: () -> Void

    private var canSend: Bool {
        hasPhoto || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                Button("카메라로 촬영", systemImage: "camera", action: camera)
                Button("갤러리에서 선택", systemImage: "photo", action: library)
            } label: {
                Image(systemName: "plus.circle.fill").font(.title2)
                    .foregroundStyle(FitcommitDesign.cardTitle).frame(width: 44, height: 44)
            }.accessibilityLabel("사진 첨부")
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
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(canSend ? FitcommitDesign.primary : Color.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel("전송")
            }
            .buttonStyle(PressButtonStyle())
            .disabled(!canSend)
            .opacity(canSend ? 1 : 0.48)
        }
        .padding(.leading, 6)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(FitcommitDesign.surface)
        .clipShape(Capsule(style: .continuous))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(canSend ? FitcommitDesign.primary : FitcommitDesign.border, lineWidth: 1)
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
                    .fill(isUser ? FitcommitDesign.primary : FitcommitDesign.surface)
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(isUser ? Color.clear : FitcommitDesign.border, lineWidth: 1)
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
