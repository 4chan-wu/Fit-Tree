import SwiftUI

struct ClosetRegistrationDetails {
    var name = ""
    var subtype = ""
    var tags = ""
    var seasons = Set<ClosetBrowseSeason>()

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
            VStack(alignment: .leading, spacing: 8) {
                Text("카테고리").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(ClosetBrowseCategory.allCases) { option in
                        chip(option.title, selected: category == option.rawValue) {
                            category = option.rawValue
                        }
                    }
                }
            }
            ClosetColorPicker(selection: $color, inline: true)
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
                            Text("계절 · 종류 · 스타일").font(.caption).foregroundStyle(.secondary)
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
                        Text("입기 좋은 계절").font(.subheadline.weight(.semibold))
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(ClosetBrowseSeason.allCases) { season in
                                chip(season.title, selected: details.seasons.contains(season)) {
                                    if !details.seasons.insert(season).inserted {
                                        details.seasons.remove(season)
                                    }
                                }
                            }
                        }
                        TextField("세부 종류 (예) 반팔티", text: $details.subtype)
                            .focused($focus, equals: .subtype)
                            .submitLabel(.next)
                            .onSubmit { focus = .tags }
                            .registrationInput()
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
