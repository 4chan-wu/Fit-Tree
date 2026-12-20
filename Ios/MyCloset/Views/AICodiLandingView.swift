import SwiftUI

struct AICodiLandingView: View {
    @Binding var isTabBarHidden: Bool
    @AppStorage private var saved: String
    let openCloset: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var occasion: String?
    @State private var style: String?
    @State private var candidates: [String: [BackendClothesRow]] = [:]
    @State private var selection: [String: Int] = [:]
    @State private var dress = false
    @State private var restoring = false
    @State private var loaded = false
    @State private var failed = false
    @State private var missingSaved = false
    @State private var retry = 0

    private let occasions = ["school", "work", "date", "walk"]
    private let styles = ["clean", "relaxed", "bold", "auto"]
    private let labels = ["school": "학교", "work": "출근", "date": "데이트", "walk": "가벼운 외출",
                          "clean": "깔끔하게", "relaxed": "편안하게", "bold": "포인트 있게", "auto": "패트리에게 맡기기",
                          "top": "상의", "bottom": "하의", "dress": "원피스", "outer": "아우터", "shoes": "신발"]
    private let icons = ["school": "graduationcap", "work": "briefcase", "date": "heart", "walk": "figure.walk",
                         "clean": "tshirt", "relaxed": "cup.and.saucer", "bold": "paintpalette", "auto": "sparkles"]

    init(accountID: String, isTabBarHidden: Binding<Bool>, openCloset: @escaping () -> Void) {
        _isTabBarHidden = isTabBarHidden
        _saved = AppStorage(wrappedValue: "", "home.outfit.\(accountID)")
        self.openCloset = openCloset
    }

    private var both: Bool { candidates["top"] != nil && candidates["bottom"] != nil }
    private var pieces: [BackendClothesRow] {
        guard dress || both else { return [] }
        let slots = (dress ? ["dress"] : ["top", "bottom"]) + ["shoes", "outer"]
        return slots.compactMap { slot in
            guard let group = candidates[slot] else { return nil }
            return group[selection[slot, default: 0]]
        }
    }
    private var signature: String {
        ([occasion ?? "", style ?? ""] + pieces.compactMap(\.id)).joined(separator: "|")
    }

    private func title(_ key: String) -> String {
        AppLanguage.text(labels[key] ?? key, locale: locale)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if occasion != nil {
                    Button {
                        if style == nil || restoring { self.occasion = nil }
                        style = nil
                        restoring = false
                        loaded = false
                        candidates = [:]
                        selection = [:]
                        failed = false
                    } label: {
                        Label("이전", systemImage: "chevron.left").frame(minHeight: 44)
                    }
                    Text(contextTitle)
                        .font(.subheadline.bold()).foregroundStyle(FitcommitDesign.cardTitle)
                }
                if style != nil {
                    result
                } else {
                    Text(occasion == nil ? LocalizedStringKey("오늘 어디 가세요?") : "어떤 느낌이 좋아요?")
                        .font(.largeTitle.bold())
                    if occasion == nil {
                        Text("내 옷장에서 어울리는 조합을 찾아드릴게요.").foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 132), spacing: 12)], spacing: 12) {
                        ForEach(occasion == nil ? occasions : styles, id: \.self) { key in
                            Button {
                                if occasion == nil { occasion = key } else { style = key }
                            } label: {
                                VStack(alignment: .leading, spacing: 16) {
                                    Image(systemName: icons[key] ?? "sparkles")
                                        .font(.title2).foregroundStyle(FitcommitDesign.cardTitle)
                                    Text(title(key)).font(.headline).foregroundStyle(.primary)
                                }
                                .padding(16).frame(maxWidth: .infinity, minHeight: 106, alignment: .leading)
                                .fitSurfaceCard()
                            }.buttonStyle(.plain)
                        }
                    }
                    if occasion == nil {
                        Button("패트리에게 맡기기") { occasion = "auto"; style = "auto" }
                            .buttonStyle(FitPrimaryButtonStyle())
                        if !saved.isEmpty {
                            Button("저장한 코디 보기") {
                                let values = saved.components(separatedBy: "|")
                                guard values.count >= 3 else { return }
                                restoring = true
                                occasion = values[0]
                                style = values[1]
                            }.frame(maxWidth: .infinity, minHeight: 48)
                        }
                    }
                }
                Divider()
                NavigationLink {
                    AIChatView(initialDraft: draft, isTabBarHidden: $isTabBarHidden, hidesTabBarOnAppear: true)
                } label: {
                    Label(pieces.isEmpty ? LocalizedStringKey("패트리와 대화하기") : "이 코디로 상담하기", systemImage: "bubble.left")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 52).fitSurfaceCard()
                }
            }
            .padding(20).padding(.bottom, 110).fitResponsiveContent(maxWidth: 540)
        }
        .background(FitcommitDesign.canvas.ignoresSafeArea())
        .fitLocalizedNavigationTitle("AI 패트리")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            NavigationLink {
                ChatHistoryView().onAppear { isTabBarHidden = true }
            } label: { Label("대화 기록", systemImage: "clock.arrow.circlepath") }
        }
        .onAppear { isTabBarHidden = false }
        .task(id: "\(style ?? "")-\(retry)") { await load() }
    }

    private var contextTitle: String {
        if occasion == "auto" { return title("auto") }
        return [occasion, style].compactMap { $0 }.map(title).joined(separator: " · ")
    }

    private var draft: String {
        guard !pieces.isEmpty else { return "" }
        let names = pieces.map { $0.displayName ?? $0.subcategory ?? title($0.mainCategory) }
        return ([contextTitle] + names).joined(separator: " · ")
            + "\n" + AppLanguage.text("이 조합에서 더 잘 어울리게 입는 팁을 알려줘.", locale: locale)
    }

    @ViewBuilder private var result: some View {
        if failed {
            Text("옷장을 불러오지 못했어요.")
            Button("다시 시도") { retry += 1 }.buttonStyle(FitPrimaryButtonStyle())
        } else if !loaded {
            ProgressView("옷장에서 어울리는 옷을 고르고 있어요…").frame(maxWidth: .infinity, minHeight: 140)
        } else if pieces.isEmpty {
            Text("상의와 하의 또는 원피스를 옷장에 등록하면 코디를 만들 수 있어요.")
            Button("내 옷장 열기", action: openCloset).buttonStyle(FitPrimaryButtonStyle())
        } else {
            Text("오늘의 추천 코디").font(.title.bold())
            if missingSaved { Text("저장했던 옷이 옷장에서 사라졌어요. 새 코디를 골라보세요.").font(.subheadline) }
            ForEach(pieces, id: \.mainCategory) { item in
                let slot = item.mainCategory
                HStack(spacing: 12) {
                    OutfitPhoto(item: item)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title(slot)).font(.caption).foregroundStyle(.secondary)
                        Text(item.displayName ?? item.subcategory ?? title(slot)).font(.headline)
                    }
                    Spacer(minLength: 0)
                    if let group = candidates[slot], group.count > 1 {
                        Button("교체") { cycle(slot) }
                            .frame(minWidth: 48, minHeight: 48)
                            .accessibilityLabel(title(slot) + " " + AppLanguage.text("교체", locale: locale))
                    }
                }.padding(12).fitSurfaceCard()
            }
            Button { saved = signature; missingSaved = false } label: {
                if saved == signature { Label("오늘의 코디로 저장했어요", systemImage: "checkmark") }
                else { Text("이 코디로 입을게요") }
            }.buttonStyle(FitPrimaryButtonStyle())
            if (both && candidates["dress"] != nil) || pieces.contains(where: { (candidates[$0.mainCategory]?.count ?? 0) > 1 }) {
                Button("다른 조합") {
                    for item in pieces { cycle(item.mainCategory) }
                    if both && candidates["dress"] != nil { dress.toggle() }
                }.frame(maxWidth: .infinity, minHeight: 48).fitSurfaceCard()
            }
        }
    }

    private func cycle(_ slot: String) {
        guard let group = candidates[slot] else { return }
        missingSaved = false
        selection[slot] = (selection[slot, default: 0] + 1) % group.count
    }

    private func load() async {
        guard let occasion, let style else { return }
        failed = false
        missingSaved = false
        do {
            let rows = try await PatriChatService.outfits(occasion: occasion, style: style)
            try Task.checkCancellation()
            candidates = Dictionary(grouping: rows, by: \.mainCategory)
            loaded = true
            dress = !both && candidates["dress"] != nil
            if restoring {
                let ids = Set(saved.components(separatedBy: "|").dropFirst(2))
                for (slot, group) in candidates {
                    if let index = group.firstIndex(where: { ids.contains($0.id ?? "") }) {
                        selection[slot] = index
                        if slot == "dress" { dress = true }
                    }
                }
                missingSaved = signature != saved
            }
        } catch { if !Task.isCancelled { failed = true } }
    }
}

private struct OutfitPhoto: View {
    let item: BackendClothesRow
    @State private var photo: UIImage?

    var body: some View {
        Group {
            if let photo { Image(uiImage: photo).resizable().scaledToFit() }
            else { Image(systemName: "tshirt").font(.title).foregroundStyle(.secondary) }
        }
        .frame(width: 72, height: 80)
        .background(FitcommitDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
        .task(id: item.id) {
            photo = nil
            for path in [item.backgroundRemovedImagePath, item.imagePath].compactMap({ $0 }) {
                if let data = try? await BackendClothesService.loadClothingImage(path: path),
                   let image = UIImage(data: data), !Task.isCancelled {
                    photo = image
                    break
                }
            }
        }
    }
}
