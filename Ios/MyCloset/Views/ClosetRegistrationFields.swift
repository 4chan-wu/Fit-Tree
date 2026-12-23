import SwiftUI

extension ClosetBrowseCategory {
    var suggestedTypes: [String] {
        switch self {
        case .top: ["반팔티", "긴팔티", "셔츠", "니트", "후드티", "블라우스"]
        case .bottom: ["청바지", "슬랙스", "면바지", "반바지", "스커트", "조거 팬츠"]
        case .outer: ["재킷", "가디건", "코트", "패딩", "바람막이", "플리스"]
        case .shoes: ["운동화", "구두", "로퍼", "부츠", "샌들"]
        case .hat: ["볼캡", "비니", "버킷햇", "베레모"]
        case .bag: ["백팩", "크로스백", "숄더백", "토트백"]
        case .dress: ["미니 원피스", "롱 원피스", "셔츠 원피스", "니트 원피스"]
        case .accessory: ["벨트", "목도리", "장갑", "선글라스", "목걸이", "시계"]
        }
    }
}

struct ClosetRegistrationDetails {
    var name = ""
    var subtype = ""
    var tags = ""
    var seasons = Set<ClosetBrowseSeason>()

    var itemType: String { subtype.trimmingCharacters(in: .whitespacesAndNewlines) }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? itemType : trimmed
    }

    func missingField(category: String, color: String) -> LocalizedStringKey? {
        if ClosetBrowseCategory(rawValue: category) == nil { return "카테고리를 선택해 주세요." }
        if itemType.isEmpty { return "세부 종류를 선택하거나 입력해 주세요." }
        if color.isEmpty { return "대표 색상을 선택해 주세요." }
        if seasons.isEmpty { return "계절을 하나 이상 선택해 주세요." }
        return nil
    }

    var seasonKeys: [String] {
        ClosetBrowseSeason.allCases.filter(seasons.contains).map(\.rawValue)
    }

    var styleTags: [String] {
        tags.split { ",，#".contains($0) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

struct ClosetRegistrationFields: View {
    @Binding var details: ClosetRegistrationDetails
    @Binding var category: String
    @Binding var color: String
    @Binding var wardrobe: String
    let wardrobes: [BackendWardrobeRow]
    let accent: String?
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.locale) private var locale
    @FocusState private var focus: Field?

    private enum Field { case name, subtype, tags }

    private var columns: [GridItem] {
        let english = locale.language.languageCode?.identifier == "en"
        let count = textSize.isAccessibilitySize ? 1 : (textSize > .large || english ? 2 : 4)
        return Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8), count: count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("코디 추천에 사용할 카테고리, 세부 종류, 대표 색상, 계절을 확인해 주세요.")
                .font(.footnote).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                Text("카테고리").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(ClosetBrowseCategory.allCases) { option in
                        chip(option.title, selected: category == option.rawValue) {
                            if category != option.rawValue {
                                category = option.rawValue
                                details.subtype = ""
                            }
                        }
                    }
                }
            }
            if let selected = ClosetBrowseCategory(rawValue: category) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("세부 종류").font(.subheadline.weight(.semibold))
                        Spacer()
                        Menu {
                            ForEach(selected.suggestedTypes, id: \.self) { key in
                                Button(LocalizedStringKey(key)) {
                                    focus = nil
                                    details.subtype = AppLanguage.text(key, locale: locale)
                                }
                            }
                        } label: {
                            Label("목록에서 선택", systemImage: "chevron.down")
                                .font(.subheadline).frame(minHeight: 44)
                        }
                    }
                    TextField("직접 입력", text: $details.subtype)
                        .accessibilityLabel("세부 종류")
                        .focused($focus, equals: .subtype)
                        .submitLabel(.done)
                        .registrationInput()
                }
            }
            ClosetColorPicker(selection: $color, inline: true)
            if let accent, accent != color {
                HStack(spacing: 8) {
                    Text("사진 속 포인트 색상").foregroundStyle(.secondary)
                    Circle().fill(ClosetItemPresentation.color(for: accent) ?? .clear)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(FitcommitDesign.border))
                    Text(LocalizedStringKey(ClosetItemPresentation.colorLabel(for: accent)))
                }
                .font(.subheadline)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("입기 좋은 계절 (복수 선택)").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(ClosetBrowseSeason.allCases) { season in
                        chip(season.title, selected: details.seasons.contains(season)) {
                            if !details.seasons.insert(season).inserted {
                                details.seasons.remove(season)
                            }
                        }
                    }
                }
            }
            VStack(spacing: 0) {
                if !wardrobes.isEmpty {
                    LabeledContent("저장할 옷장") {
                        Picker("", selection: $wardrobe) {
                            if !wardrobes.contains(where: \.isDefault) {
                                Text("기본 옷장").tag("")
                            }
                            ForEach(wardrobes) { row in Text(row.name).tag(row.id) }
                        }
                        .labelsHidden()
                        .lineLimit(1)
                        .frame(minHeight: 50)
                    }
                    Divider()
                }
                Button {
                    focus = nil
                    expanded.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: expanded ? "minus" : "plus")
                            .font(.subheadline.bold())
                        Text(expanded ? "상세 정보 접기" : "상세 정보 추가")
                        Spacer()
                        if !expanded {
                            Text("옷 이름 · 스타일 태그").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(FitcommitDesign.cardTitle)
                    .frame(minHeight: 50)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? Text("상세 정보 접기") : Text("상세 정보 추가"))

                if expanded {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Text("옷 이름").font(.subheadline.weight(.semibold))
                                Text("선택 입력").font(.caption).foregroundStyle(.secondary)
                            }
                            TextField("예) 네이비 오버핏 반팔티", text: $details.name)
                                .accessibilityLabel("옷 이름")
                                .focused($focus, equals: .name)
                                .submitLabel(.done)
                                .registrationInput()
                        }
                        TextField("스타일 태그 (예) 캐주얼, 미니멀", text: $details.tags)
                            .focused($focus, equals: .tags)
                            .submitLabel(.done)
                            .registrationInput()
                    }
                    .padding(.bottom, 14)
                }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .fitSurfaceCard()
        }
    }

    private func chip(_ label: LocalizedStringKey, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button {
            focus = nil
            action()
        } label: {
            HStack(spacing: 3) {
                if selected {
                    Image(systemName: "checkmark").font(.caption.bold()).accessibilityHidden(true)
                }
                Text(label).font(.subheadline.weight(selected ? .semibold : .regular))
                    .minimumScaleFactor(0.9)
            }
            .foregroundStyle(selected ? FitcommitDesign.cardTitle : .primary)
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(selected ? FitcommitDesign.primary.opacity(0.1) : FitcommitDesign.surface,
                        in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(selected ? FitcommitDesign.primary : FitcommitDesign.border,
                                  lineWidth: selected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension View {
    func registrationInput() -> some View {
        self.font(.body)
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(FitcommitDesign.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(FitcommitDesign.border))
    }
}
