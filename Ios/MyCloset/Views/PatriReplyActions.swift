import SwiftUI

enum PatriReview: Equatable {
    case rating(String?, reason: String? = nil)
    case report(String, details: String)

    var rpc: String {
        switch self {
        case .rating: "set_patri_feedback"
        case .report: "report_patri_reply"
        }
    }

    func payload(message: Int64) throws -> Data {
        var values: [String: Any] = ["p_message": message]
        switch self {
        case .rating(let rating, let reason):
            if let rating { values["p_rating"] = rating } else { values["p_rating"] = NSNull() }
            if let reason { values["p_reason"] = reason }
        case .report(let reason, let details):
            values["p_reason"] = reason
            values["p_details"] = details.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return try JSONSerialization.data(withJSONObject: values)
    }
}

@MainActor @Observable
final class PatriReviewState {
    var rating: String?
    var reported = false
    var saving = false
    var retry: PatriReview?
    var notice: LocalizedStringKey?

    func perform(_ action: PatriReview, submit: () async throws -> Void) async {
        guard !saving else { return }
        if case .report = action, reported { return }
        saving = true
        retry = nil
        notice = nil
        defer { saving = false }
        do {
            try await submit()
            switch action {
            case .rating(let rating, _): self.rating = rating
            case .report:
                reported = true
                notice = "신고가 접수됐습니다. 검토에 도움을 주셔서 감사합니다."
            }
        } catch {
            retry = action
            if error is PatriChatService.ReviewLimit {
                notice = "신고는 10분에 5건까지 가능합니다. 잠시 후 다시 시도해 주세요."
            } else if (error as? URLError)?.code == .userAuthenticationRequired {
                notice = "로그인 상태를 확인한 뒤 다시 시도해 주세요."
            } else {
                notice = "저장 여부를 확인하지 못했어요. 다시 시도해 주세요."
            }
        }
    }
}

// Row state survives LazyVStack eviction without refreshing unrelated bubbles.
@MainActor
final class PatriReviewStore {
    private var rows: [Int64: PatriReviewState] = [:]
    private let owner = AuthenticationManager.shared.currentUserID
    func state(_ id: Int64) -> PatriReviewState {
        if let row = rows[id] { return row }
        let row = PatriReviewState()
        rows[id] = row
        return row
    }

    func restore(_ turns: [PatriChatService.Turn]) {
        for turn in turns where turn.sender_type == "assistant" {
            let rating = turn.ai_message_feedback?.first?.rating
            let reported = turn.ai_message_reports?.first?.message_id == turn.id
            if rating != nil || reported {
                let row = state(turn.id)
                row.rating = rating
                row.reported = reported
            }
        }
    }

    func submit(_ action: PatriReview, id: Int64) {
        let row = state(id)
        Task { [owner] in
            await row.perform(action) {
                guard let owner else { throw URLError(.userAuthenticationRequired) }
                try await PatriChatService.review(message: id, owner: owner, action: action)
            }
        }
    }
}

private enum ReasonSheet: String, Identifiable {
    case feedback, report
    var id: String { rawValue }
    var reasons: [(String, LocalizedStringKey)] {
        switch self {
        case .feedback:
            [("taste","내 취향과 맞지 않아요"), ("closet","보유한 옷과 맞지 않아요"),
             ("occasion","상황이나 날씨에 맞지 않아요"), ("detail","설명이 부족해요"),
             ("incorrect","잘못된 정보예요"), ("other","기타")]
        case .report:
            [("offensive","부적절하거나 불쾌한 내용"), ("hate","차별 및 혐오 표현"),
             ("sexual","성적인 콘텐츠"), ("danger","폭력적이거나 위험한 내용"),
             ("privacy","개인정보 침해"), ("incorrect","잘못된 정보"), ("other","기타")]
        }
    }
}

struct PatriReplyActions: View {
    let messageID: Int64
    let store: PatriReviewStore
    @State private var sheet: ReasonSheet?
    private var state: PatriReviewState { store.state(messageID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) {
                thumb("up", label: "좋아요", symbol: "hand.thumbsup")
                thumb("down", label: "아쉬워요", symbol: "hand.thumbsdown")
                Menu {
                    if state.reported {
                        Label("신고됨", systemImage: "checkmark")
                    } else {
                        Button(role: .destructive) { sheet = .report } label: {
                            Label("답변 신고", systemImage: "flag")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("답변 더보기")
                if state.reported { Text("신고됨").font(.caption) }
                if state.saving { ProgressView().controlSize(.small) }
            }
            .disabled(state.saving)
            if let notice = state.notice { Text(notice).font(.footnote) }
            if let retry = state.retry {
                Button("다시 시도") { store.submit(retry, id: messageID) }
                    .frame(minWidth: 44, minHeight: 44).foregroundStyle(FitcommitDesign.cardTitle)
            }
        }
        .font(.body)
        .foregroundStyle(.secondary)
        .sheet(item: $sheet) { kind in
            PatriReasonForm(kind: kind) { store.submit($0, id: messageID) }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private func thumb(_ value: String, label: LocalizedStringKey, symbol: String) -> some View {
        let selected = state.rating == value
        return Button {
            if selected { store.submit(.rating(nil), id: messageID) }
            else if value == "down" { sheet = .feedback }
            else { store.submit(.rating(value), id: messageID) }
        } label: {
            Image(systemName: selected ? symbol + ".fill" : symbol)
                .foregroundStyle(selected ? FitcommitDesign.cardTitle : Color.secondary)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PatriReasonForm: View {
    let kind: ReasonSheet
    let submit: (PatriReview) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?
    @State private var details = ""
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(kind.reasons, id: \.0) { key, label in
                        Button {
                            selected = selected == key ? nil : key
                        } label: {
                            HStack {
                                Text(label).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: selected == key ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected == key ? FitcommitDesign.cardTitle : Color.secondary)
                            }.padding(.horizontal, 14).frame(minHeight: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(FitcommitDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityAddTraits(selected == key ? .isSelected : [])
                    }
                    if kind == .report {
                        TextField("추가 설명 (선택, 최대 500자)", text: $details, axis: .vertical)
                            .lineLimit(2...5).padding(14)
                            .background(FitcommitDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                            .onChange(of: details) { _, newValue in
                                if newValue.unicodeScalars.count > 500 {
                                    details = String(newValue.unicodeScalars.prefix(500))
                                }
                            }
                        Text("이름이나 연락처 등 개인정보는 적지 마세요.").font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(FitcommitDesign.horizontalPadding).fitResponsiveContent()
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    if kind == .report { confirm = true }
                    else { submit(.rating("down", reason: selected)); dismiss() }
                } label: {
                    if kind == .report { Text("신고 보내기") } else { Text("평가 보내기") }
                }
                .buttonStyle(FitPrimaryButtonStyle())
                .disabled(kind == .report && selected == nil)
                .padding(.horizontal, FitcommitDesign.horizontalPadding)
                .padding(.vertical, 8)
                .fitResponsiveContent()
                .background(FitcommitDesign.canvas)
            }
            .background(FitcommitDesign.canvas.ignoresSafeArea())
            .navigationTitle(kind == .report ? Text("답변 신고") : Text("아쉬운 이유 (선택)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } } }
            .alert("이 답변을 신고할까요?", isPresented: $confirm) {
                Button("취소", role: .cancel) {}
                Button("신고 보내기", role: .destructive) {
                    if let selected { submit(.report(selected, details: details)); dismiss() }
                }
            } message: {
                Text("운영자가 해당 답변과 신고 내용을 검토합니다. 첨부 사진과 대화 전체는 신고에 포함하지 않습니다.")
            }
        }
    }
}
