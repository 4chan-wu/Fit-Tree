import SwiftUI

enum ClosetBrowseCategory: String, CaseIterable, Identifiable {
    case top, bottom, outer, shoes, hat, bag, dress, accessory

    var id: Self { self }
    var title: LocalizedStringKey { LocalizedStringKey(label) }

    var label: String {
        switch self {
        case .top: "상의"
        case .bottom: "하의"
        case .outer: "아우터"
        case .shoes: "신발"
        case .hat: "모자"
        case .bag: "가방"
        case .dress: "원피스"
        case .accessory: "소품"
        }
    }

    var aliases: [String] {
        switch self {
        case .top: ["top", "shirt", "blouse", "sweater", "상의", "티셔츠", "셔츠", "블라우스", "니트"]
        case .bottom: ["bottom", "pants", "jeans", "skirt", "하의", "바지", "데님", "스커트", "치마"]
        case .outer: ["outer", "jacket", "coat", "아우터", "재킷", "자켓", "코트"]
        case .shoes: ["shoe", "sneaker", "boot", "신발", "운동화", "구두", "부츠"]
        case .hat: ["hat", "cap", "beanie", "모자", "비니"]
        case .bag: ["bag", "backpack", "가방", "백팩"]
        case .dress: ["dress", "원피스", "드레스"]
        case .accessory: ["accessory", "accessories", "소품", "액세서리", "악세서리"]
        }
    }

    static func match(_ value: String) -> Self? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let direct = Self(rawValue: normalized) { return direct }
        return allCases.first { option in
            option.aliases.contains { normalized.contains($0) }
        }
    }
}

enum ClosetBrowseSeason: String, CaseIterable, Identifiable {
    case spring, summer, fall, winter

    var id: Self { self }
    var title: LocalizedStringKey { LocalizedStringKey(label) }

    var label: String {
        switch self {
        case .spring: "봄"
        case .summer: "여름"
        case .fall: "가을"
        case .winter: "겨울"
        }
    }

    static func isAllSeason(_ value: String) -> Bool {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["all", "all-season", "all season", "all seasons", "all-seasons", "사계절"].contains(key)
    }

    func matches(_ value: String) -> Bool {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return key.contains(rawValue) || key.contains(label) || Self.isAllSeason(key)
            || (self == .fall && key.contains("autumn"))
    }
}

enum ClosetBrowseSort: String, CaseIterable, Identifiable {
    case latest, oldest, name, nameDescending

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .latest: "최신순"
        case .oldest: "오래된순"
        case .name: "이름순"
        case .nameDescending: "이름 역순"
        }
    }

    func ordered(_ items: [ClosetItem], locale: Locale) -> [ClosetItem] {
        items.sorted { left, right in
            if self == .name || self == .nameDescending {
                let leftName = left.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let rightName = right.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if leftName.isEmpty != rightName.isEmpty { return !leftName.isEmpty }
                let comparison = leftName.compare(rightName, options: [.caseInsensitive, .numeric], locale: locale)
                if comparison != .orderedSame {
                    return comparison == (self == .name ? .orderedAscending : .orderedDescending)
                }
            }

            if left.timestamp != right.timestamp {
                return self == .oldest ? left.timestamp < right.timestamp : left.timestamp > right.timestamp
            }
            return left.id.uuidString < right.id.uuidString
        }
    }
}

enum ClosetItemPresentation {
    nonisolated fileprivate static let colors: [(hex: String, label: String, aliases: [String])] = [
        ("#141414", "블랙", ["black", "검정", "검정색", "검은색", "까망", "블랙"]),
        ("#F5F5F5", "화이트", ["white", "흰색", "하양", "하얀색", "화이트"]),
        ("#8C8C8C", "그레이", ["gray", "grey", "회색", "그레이"]),
        ("#14235A", "네이비", ["navy", "네이비", "남색", "곤색"]),
        ("#3264D2", "블루", ["blue", "파랑", "파란색", "푸른색", "청색", "블루"]),
        ("#785032", "브라운", ["brown", "갈색", "밤색", "브라운"]),
        ("#D2BE96", "베이지", ["beige", "베이지"]),
        ("#DC2828", "레드", ["red", "빨강", "빨간색", "붉은색", "레드"]),
        ("#E682AA", "핑크", ["pink", "분홍", "분홍색", "핑크"]),
        ("#329650", "그린", ["green", "초록", "초록색", "녹색", "그린"]),
        ("#E6D232", "옐로", ["yellow", "노랑", "노란색", "옐로", "옐로우"]),
        ("#8250B4", "퍼플", ["purple", "보라", "보라색", "퍼플"]),
        ("#E38236", "오렌지", ["orange", "주황", "주황색", "오렌지"]),
    ]

    static func name(for item: ClosetItem, locale: Locale) -> String {
        let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        let subcategory = item.subcategory.trimmingCharacters(in: .whitespacesAndNewlines)
        return subcategory.isEmpty ? category(for: item, locale: locale) : subcategory
    }

    static func category(for item: ClosetItem, locale: Locale) -> String {
        if let match = ClosetBrowseCategory.match(item.category) {
            return AppLanguage.text(match.label, locale: locale)
        }
        return item.category.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
            ?? AppLanguage.text("미분류", locale: locale)
    }

    static func searchText(for item: ClosetItem, locale: Locale) -> String {
        var terms = [item.name, item.category, item.subcategory, item.color, item.season] + item.styleTags
        if let match = ClosetBrowseCategory.match(item.category) { terms += match.aliases }
        if let palette = paletteColor(for: item.color) { terms += palette.aliases }
        if ClosetBrowseSeason.isAllSeason(item.season) { terms += ["사계절", "all-season"] }
        for season in ClosetBrowseSeason.allCases where season.matches(item.season) {
            terms += [season.rawValue, season.label]
        }
        return terms.joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
    }

    static func colorLabel(for value: String) -> String {
        paletteColor(for: value)?.label ?? "기타 색상"
    }

    static func color(for value: String) -> Color? {
        if let hex = rgbHex(value) { return Color(hexString: hex) }
        return paletteColor(for: value).flatMap { Color(hexString: $0.hex) }
    }

    private static func paletteColor(for value: String) -> (hex: String, label: String, aliases: [String])? {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let named = colors.first(where: { $0.aliases.contains(key) }) { return named }
        guard let hex = rgbHex(key), let rgb = Int(hex, radix: 16) else { return nil }
        return colors.min {
            distance(rgb, $0.hex) < distance(rgb, $1.hex)
        }
    }

    private static func rgbHex(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        var digits = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        if digits.count == 3, trimmed.hasPrefix("#") {
            digits = digits.map { "\($0)\($0)" }.joined()
        }
        if digits.count == 8, trimmed.hasPrefix("#") {
            digits = String(digits.suffix(6))
        }
        return digits.count == 6 && Int(digits, radix: 16) != nil ? digits : nil
    }

    private static func distance(_ value: Int, _ paletteHex: String) -> Int {
        let palette = Int(paletteHex.dropFirst(), radix: 16) ?? 0
        var result = 0
        for shift in [0, 8, 16] {
            let delta = ((value >> shift) & 255) - ((palette >> shift) & 255)
            result += delta * delta
        }
        return result
    }
}

private extension String {
    var nilIfBlank: String? { isEmpty ? nil : self }
}

nonisolated struct GarmentColors: Sendable {
    let main: String
    let accent: String?
    let coverage: Double
}

// Quantize directly into the closet palette so both clients store the same search keys.
nonisolated struct GarmentHistogram {
    private static let palette = ClosetItemPresentation.colors.map { color in
        let rgb = Int(color.hex.dropFirst(), radix: 16)!
        return (name: color.aliases[0], r: rgb >> 16, g: rgb >> 8 & 255, b: rgb & 255)
    }

    private struct Bin {
        var count = 0, red = 0, green = 0, blue = 0
        func contrast(to other: Bin) -> Int {
            let dr = red / count - other.red / other.count
            let dg = green / count - other.green / other.count
            let db = blue / count - other.blue / other.count
            return dr * dr + dg * dg + db * db
        }
    }

    private var bins = Array(repeating: Bin(), count: palette.count)

    mutating func add(_ r: Int, _ g: Int, _ b: Int) {
        var best = 0, minimum = Int.max
        for (index, target) in Self.palette.enumerated() {
            let dr = r - target.r, dg = g - target.g, db = b - target.b
            let distance = dr * dr + dg * dg + db * db
            if distance < minimum {
                minimum = distance
                best = index
            }
        }
        bins[best].count += 1
        bins[best].red += r
        bins[best].green += g
        bins[best].blue += b
    }

    func result(area: Int, allowAccent: Bool) -> GarmentColors? {
        let total = bins.reduce(0) { $0 + $1.count }
        guard total > 0, total * 1000 >= area * 15,
              let main = bins.indices.max(by: { bins[$0].count < bins[$1].count }) else { return nil }
        var accent: String?
        var bestScore = 0
        // Reject tiny specks and nearby shades. Score the remaining colors by area and contrast.
        for i in bins.indices where allowAccent && i != main && bins[i].count * 50 >= total {
            let contrast = bins[i].contrast(to: bins[main])
            let score = contrast * bins[i].count
            if contrast >= 165 * 165 && score > bestScore {
                accent = Self.palette[i].name
                bestScore = score
            }
        }
        return GarmentColors(main: Self.palette[main].name, accent: accent, coverage: Double(total) / Double(area))
    }
}
