import SwiftUI

struct ChatHistoryView: View {
    @State private var searchText = ""
    @State private var hasAppeared = false

    @State private var chatRooms: [ChatRoom] = []
    @State private var isLoading = true
    @State private var loadError: String?

    private var filteredRooms: [ChatRoom] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return chatRooms }

        return chatRooms.filter {
            ($0.title ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()

            BackgroundBlurView()
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if isLoading {
                        ProgressView()
                    } else if let loadError {
                        Text(loadError)
                        Button("다시 시도") { Task { await reload() } }
                    } else if filteredRooms.isEmpty {
                        if searchText.isEmpty { Text("아직 대화 기록이 없어요.") }
                        else { Text("검색 결과가 없습니다.") }
                    }
                    ForEach(Array(filteredRooms.enumerated()), id: \.element.id) { index, room in
                        NavigationLink {
                            AIChatView(chatRoomID: room.id)
                        } label: {
                            ChatRoomCard(room: room)
                                .opacity(hasAppeared ? 1 : 0)
                                .offset(y: hasAppeared ? 0 : 28)
                                .animation(
                                    .spring(response: 0.5, dampingFraction: 0.86)
                                        .delay(Double(index) * 0.045),
                                    value: hasAppeared
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .searchable(text: $searchText, prompt: "채팅 제목 검색")
        }
        .fitLocalizedNavigationTitle("채팅 기록")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    AIChatView()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.primary)
                        .accessibilityLabel("새 채팅")
                }
            }
        }
        .task { await reload() }
        .onAppear {
            hasAppeared = true
        }
    }

    private func reload() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            chatRooms = try await PatriChatService.rooms()
        } catch {
            loadError = error.localizedDescription
        }
    }
}

struct BackgroundBlurView: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.18))
                    .frame(width: 300, height: 300)
                    .blur(radius: 88)
                    .position(x: geometry.size.width * 0.16, y: geometry.size.height * 0.16)

                Circle()
                    .fill(Color.purple.opacity(0.17))
                    .frame(width: 340, height: 340)
                    .blur(radius: 98)
                    .position(x: geometry.size.width * 0.88, y: geometry.size.height * 0.38)

                Circle()
                    .fill(Color.cyan.opacity(0.1))
                    .frame(width: 240, height: 240)
                    .blur(radius: 76)
                    .position(x: geometry.size.width * 0.34, y: geometry.size.height * 0.78)
            }
        }
    }
}

private struct ChatRoomCard: View {
    let room: ChatRoom
    @Environment(\.colorScheme) private var colorScheme

    private var borderColor: Color {
        colorScheme == .dark ? .white.opacity(0.18) : .black.opacity(0.08)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "message")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.primary)
                .frame(width: 42, height: 42)
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle()
                        .stroke(borderColor, lineWidth: 0.8)
                }

            Text(room.title ?? String(localized: "새 채팅"))
                .font(.system(.headline, design: .rounded).weight(.semibold))
                .lineLimit(2)
            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(.footnote, design: .rounded).weight(.light))
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(borderColor, lineWidth: 0.8)
        }
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

#Preview {
    NavigationStack {
        ChatHistoryView()
    }
}
