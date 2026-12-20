import ImageIO
import SwiftUI

struct ClosetWorkspace: View {
    let items: [ClosetItem]
    let hasFilters: Bool
    let isLoading: Bool
    let loadFailed: Bool
    let wardrobeError: Bool
    let wardrobes: [BackendWardrobeRow]
    @Binding var isUnworn: Bool
    @Binding var search: String
    @Binding var wardrobeID: String?
    @Binding var category: ClosetBrowseCategory?
    @Binding var season: ClosetBrowseSeason?
    @Binding var sort: ClosetBrowseSort
    let photoVersions: [UUID: Int]
    let camera: () -> Void
    let photoLibrary: () -> Void
    let manage: () -> Void
    let open: (ClosetItem) -> Void
    let delete: (ClosetItem) -> Void
    let isDeleting: Bool
    let reload: () async -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                HStack(spacing: 8) {
                    searchField
                    seasonMenu
                }

                VStack(alignment: .leading, spacing: 8) {
                    toolbar
                    categoryChips
                }

                if loadFailed || wardrobeError {
                    Button {
                        Task { await reload() }
                    } label: {
                        Label("옷장을 동기화하지 못했습니다. 다시 시도", systemImage: "arrow.clockwise")
                            .font(.footnote.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .frame(minHeight: 44)
                    }
                    .foregroundStyle(FitcommitDesign.cardTitle)
                }

                if items.isEmpty {
                    if isLoading {
                        ProgressView("옷장을 불러오는 중")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                    } else if loadFailed && !hasFilters {
                        emptyState(.offline)
                    } else {
                        emptyState(hasFilters ? .filtered : .empty)
                    }
                } else {
                    itemGrid
                }
            }
            .padding(.horizontal, FitcommitDesign.horizontalPadding)
            .padding(.top, 16)
            .padding(.bottom, 116)
            .fitResponsiveContent()
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await reload() }
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))

        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(isUnworn ? "안 입는 옷" : "내 옷장")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(items.count)개")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            addMenu
        }
    }

    private var addMenu: some View {
        Menu {
            Button(action: camera) { Label("사진 촬영하기", systemImage: "camera") }
            Button(action: photoLibrary) { Label("갤러리에서 선택하기", systemImage: "photo.on.rectangle") }
        } label: {
            Label("옷 추가", systemImage: "plus")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(FitcommitDesign.primaryDark, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("옷 이름, 종류, 색상 검색", text: $search)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)

            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("검색어 지우기")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, search.isEmpty ? 14 : 0)
        .frame(minHeight: 48)
        .fitSurfaceCard(cornerRadius: 14)
    }

    private var toolbar: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))

        return layout {
            Menu {
                Picker("옷장", selection: $wardrobeID) {
                    Text("모든 옷장").tag(nil as String?)
                    ForEach(wardrobes) { wardrobe in
                        Text(verbatim: wardrobe.name).tag(Optional(wardrobe.id))
                    }
                }
                Divider()
                Button(action: manage) { Label("옷장 관리", systemImage: "folder.badge.gearshape") }
            } label: {
                toolbarControl(icon: "square.grid.2x2") {
                    if let current = wardrobes.first(where: { $0.id == wardrobeID }) {
                        Text(verbatim: current.name)
                            .lineLimit(1)
                    } else {
                        Text("모든 옷장")
                    }
                }
            }
            .buttonStyle(.plain)

            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }

            Menu {
                Picker("정렬", selection: $sort) {
                    ForEach(ClosetBrowseSort.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
            } label: {
                toolbarControl(icon: "arrow.up.arrow.down") {
                    Text(sort.title)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var seasonMenu: some View {
        Menu {
            Picker("계절", selection: $season) {
                Text("모든 계절").tag(nil as ClosetBrowseSeason?)
                ForEach(ClosetBrowseSeason.allCases) { option in
                    Text(option.title).tag(Optional(option))
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.title3.weight(.medium))
                .foregroundStyle(season == nil ? Color.primary : FitcommitDesign.cardTitle)
                .frame(width: 48, height: 48)
                .overlay(alignment: .topTrailing) {
                    if season != nil {
                        Circle()
                            .fill(FitcommitDesign.cardTitle)
                            .frame(width: 6, height: 6)
                            .padding(8)
                    }
                }
                .fitSurfaceCard(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("계절")
        .accessibilityValue(Text(season?.title ?? "모든 계절"))
    }

    private func toolbarControl<Content: View>(icon: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(FitcommitDesign.cardTitle)
                .accessibilityHidden(true)
            content()
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .frame(minHeight: 44)
        .fitSurfaceCard(cornerRadius: 12)
    }

    private var categoryChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("전체", selection: nil)
                ForEach(ClosetBrowseCategory.allCases) { option in
                    chip(option.title, selection: option)
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityLabel("종류")
    }

    private func chip(_ title: LocalizedStringKey, selection: ClosetBrowseCategory?) -> some View {
        let selected = selection == category
        return Button {
            category = selection
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    selected ? FitcommitDesign.primaryDark : FitcommitDesign.surface,
                    in: Capsule()
                )
                .overlay {
                    if !selected { Capsule().strokeBorder(FitcommitDesign.border, lineWidth: 1) }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var itemGrid: some View {
        let minimumWidth: CGFloat = typeSize.isAccessibilitySize ? 260 : 132
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: 12)], spacing: 12) {
            ForEach(items) { item in
                Button { open(item) } label: {
                    ClosetWorkspaceCard(item: item, photoVersion: photoVersions[item.id, default: 0])
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button { open(item) } label: {
                        Label("수정하기", systemImage: "pencil")
                    }
                    Button(role: .destructive) { delete(item) } label: {
                        Label("삭제하기", systemImage: "trash")
                    }
                    .disabled(isDeleting)
                }
            }
        }
    }

    private enum EmptyState {
        case empty, filtered, offline

        var title: LocalizedStringKey {
            switch self {
            case .empty: "옷장이 비어 있어요"
            case .filtered: "검색 결과가 없어요"
            case .offline: "옷장을 불러오지 못했어요"
            }
        }

        var detail: LocalizedStringKey {
            switch self {
            case .empty: "사진을 찍거나 앨범에서 첫 옷을 추가하세요."
            case .filtered: "검색어나 필터를 바꿔 보세요."
            case .offline: "연결을 확인한 뒤 다시 시도하세요."
            }
        }

        var icon: String {
            switch self {
            case .empty: "hanger"
            case .filtered: "magnifyingglass"
            case .offline: "wifi.slash"
            }
        }
    }

    private func emptyState(_ state: EmptyState) -> some View {
        VStack(spacing: 10) {
            Image(systemName: state.icon)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(FitcommitDesign.cardTitle)
                .frame(width: 62, height: 62)
                .background(FitcommitDesign.cardTitle.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
                .accessibilityHidden(true)
            Text(state.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(state.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            switch state {
            case .empty:
                addMenu.padding(.top, 4)
            case .filtered:
                Button("필터 초기화") {
                    search = ""
                    wardrobeID = nil
                    category = nil
                    season = nil
                    isUnworn = false
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(FitcommitDesign.cardTitle)
                .frame(minHeight: 44)
            case .offline:
                Button("다시 시도") { Task { await reload() } }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(FitcommitDesign.cardTitle)
                    .frame(minHeight: 44)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
        .fitSurfaceCard(cornerRadius: 20)
    }
}

private struct ClosetWorkspaceCard: View {
    let item: ClosetItem
    let photoVersion: Int
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ClosetThumbnail(item: item, version: photoVersion)
                .overlay(alignment: .topTrailing) {
                    if let status {
                        Text(status.title)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(status.color)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(FitcommitDesign.surface, in: Capsule())
                            .padding(8)
                    }
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: ClosetItemPresentation.name(for: item, locale: locale))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(verbatim: ClosetItemPresentation.category(for: item, locale: locale))
                        .lineLimit(1)
                    if let color = ClosetItemPresentation.color(for: item.color) {
                        Circle()
                            .fill(color)
                            .overlay { Circle().strokeBorder(FitcommitDesign.border, lineWidth: 1) }
                            .frame(width: 10, height: 10)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.primary)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .fitSurfaceCard(cornerRadius: 16)
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var status: (title: LocalizedStringKey, color: Color)? {
        if item.syncStatus == "sync_failed" { return ("동기화 실패", .red) }
        if item.analysisStatus == "failed" { return ("분석 실패", .orange) }
        if item.analysisStatus == "pending", item.needsAnalysis { return ("분석 대기", .secondary) }
        return nil
    }
}

private struct ClosetThumbnail: View {
    let item: ClosetItem
    let version: Int
    @Environment(\.displayScale) private var scale
    @State private var pixelSize = 0
    @State private var thumbnail: UIImage?

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 64
        cache.totalCostLimit = 28 * 1024 * 1024
        return cache
    }()

    private var cacheKey: String {
        let original = item.localImagePath ?? ""
        let cutout = item.backgroundRemovedImagePath ?? ""
        return "\(item.id.uuidString):\(original):\(cutout):\(version):\(pixelSize)"
    }

    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.045))
            .aspectRatio(4.0 / 5.0, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    Group {
                        if let thumbnail {
                            Image(uiImage: thumbnail)
                                .resizable()
                                .scaledToFit()
                                .padding(6)
                        } else {
                            Image(systemName: "tshirt")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .accessibilityHidden(true)
            .onGeometryChange(for: Int.self) { geometry in
                // Reuse previews when nearby screen widths resolve to the same pixel bucket.
                let pixels = ceil(max(geometry.size.width, geometry.size.height) * scale / 128) * 128
                return Int(min(768, max(128, pixels)))
            } action: { newSize in
                pixelSize = newSize
            }
            .task(id: cacheKey) {
                await loadThumbnail(key: cacheKey, size: pixelSize)
            }
    }

    private func loadThumbnail(key: String, size: Int) async {
        guard size > 0 else { return }
        if let cached = Self.cache.object(forKey: key as NSString) {
            thumbnail = cached
            return
        }

        var data = item.imageData
        if data.isEmpty {
            for path in [item.backgroundRemovedImagePath, item.localImagePath].compactMap({ $0 }) {
                guard !Task.isCancelled else { return }
                if let downloaded = try? await BackendClothesService.loadClothingImage(path: path),
                   !downloaded.isEmpty {
                    data = downloaded
                    break
                }
            }
        }
        guard !Task.isCancelled, !data.isEmpty else { return }

        let image = await Task.detached(priority: .utility) { [data] in
            Self.decode(data, maxPixelSize: size)
        }.value
        guard !Task.isCancelled, let image else { return }

        let preview = UIImage(cgImage: image)
        Self.cache.setObject(preview, forKey: key as NSString, cost: image.bytesPerRow * image.height)
        thumbnail = preview
    }

    nonisolated private static func decode(_ data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(
            data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { return nil }

        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary)
    }
}
