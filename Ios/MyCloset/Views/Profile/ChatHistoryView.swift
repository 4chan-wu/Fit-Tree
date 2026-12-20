import SwiftUI

struct ChatHistoryView: View {
    @State private var searchText = ""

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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if isLoading && chatRooms.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(30)
                } else if let loadError {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(loadError, systemImage: "icloud.slash")
                        Button("다시 시도") { Task { await reload() } }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .fitSurfaceCard()
                } else if filteredRooms.isEmpty {
                    if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView("아직 대화 기록이 없어요.", systemImage: "message")
                            .fitSurfaceCard()
                    } else {
                        ContentUnavailableView("검색 결과가 없습니다.", systemImage: "magnifyingglass")
                            .fitSurfaceCard()
                    }
                }
                ForEach(filteredRooms) { room in
                    NavigationLink {
                        AIChatView(chatRoomID: room.id)
                    } label: {
                        FitHistoryRow(systemImage: "message") {
                            Text(room.title ?? String(localized: "새 채팅"))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, FitcommitDesign.horizontalPadding)
            .padding(.vertical, 16)
            .fitResponsiveContent()
        }
        .background(FitcommitDesign.canvas.ignoresSafeArea())
        .searchable(text: $searchText, prompt: "채팅 제목 검색")
        .fitLocalizedNavigationTitle("채팅 기록")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    AIChatView()
                } label: {
                    Label("새 채팅", systemImage: "plus")
                }
            }
        }
        .task { await reload() }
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

#Preview {
    NavigationStack {
        ChatHistoryView()
    }
}
