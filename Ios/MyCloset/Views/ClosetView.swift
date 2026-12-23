import SwiftUI
import SwiftData
import PhotosUI
import UIKit

enum ClosetInitialFilter {
    case all
    case unworn
}

struct ClosetView: View {
    @Query(sort: \ClosetItem.timestamp, order: .reverse) private var items: [ClosetItem]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(\.isFloatingTabBarVisible) private var rootTabBarVisible
    @State private var isTabBarVisible = true
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var activeSheet: ClosetActiveSheet?
    @State private var cameraErrorMessage: String?
    @State private var itemPendingDeletion: ClosetItem?
    @State private var deletionError: String?
    @State private var deletionInProgress: UUID?
    @State private var removedRemoteIDs: Set<String> = []
    @State private var refreshGeneration = UUID()
    @State private var loadFailed = false
    @State private var backendItems: [ClosetItem] = []
    @State private var isUsingBackendItems = false
    @State private var wardrobes: [BackendWardrobeRow] = []
    @State private var selectedWardrobeID: String?
    @State private var wardrobeErrorMessage: String?
    @State private var search = ""
    @State private var category: ClosetBrowseCategory?
    @State private var season: ClosetBrowseSeason?
    @State private var sort = ClosetBrowseSort.latest
    @State private var isLoading = true
    @State private var photoVersions: [UUID: Int] = [:]
    @State private var showsUnworn: Bool

    init(initialFilter: ClosetInitialFilter = .all) {
        _showsUnworn = State(initialValue: initialFilter == .unworn)
    }

    var body: some View {
        NavigationStack {
            ClosetWorkspace(
                items: displayedItems,
                hasFilters: showsFilteredResults,
                isLoading: isLoading,
                loadFailed: loadFailed,
                wardrobeError: wardrobeErrorMessage != nil,
                wardrobes: wardrobes,
                isUnworn: $showsUnworn,
                search: $search,
                wardrobeID: $selectedWardrobeID,
                category: $category,
                season: $season,
                sort: $sort,
                photoVersions: photoVersions,
                camera: presentCamera,
                photoLibrary: presentPhotoLibrary,
                manage: { activeSheet = .wardrobes },
                open: { activeSheet = .detail($0) },
                delete: { itemPendingDeletion = $0 },
                isDeleting: deletionInProgress != nil,
                reload: reload
            )
            .background(FitcommitDesign.canvas.ignoresSafeArea())
            .fitLocalizedNavigationTitle(showsUnworn ? "안 입는 옷" : "내 옷장")
            .navigationBarTitleDisplayMode(.inline)
            .environment(\.isFloatingTabBarVisible, bridgedTabBarVisibility)
            .photosPicker(
                isPresented: $isPhotoPickerPresented,
                selection: $selectedPhotoItem,
                matching: .images
            )
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .camera:
                    CameraImagePicker { image in
                        activeSheet = nil
                        prepareAndPresentUploadSheet(with: image)
                    }
                    .ignoresSafeArea()
                case .upload(let uploadImage):
                    ClothesUploadView(
                        image: uploadImage.image,
                        selectedWardrobeID: selectedWardrobeID,
                        wardrobes: wardrobes
                    )
                case .detail(let item):
                    ClothingDetailView(item: item, wardrobes: wardrobes, onSaved: { saved in
                        // Retain the committed edit even if the post-dismiss refresh fails.
                        if let id = saved.remoteID, let index = backendItems.firstIndex(where: { $0.remoteID == id }) {
                            backendItems[index] = saved
                        }
                    }, onDelete: {
                        try await removeItem(item)
                    })
                case .wardrobes:
                    WardrobeManagementView(wardrobes: wardrobes) {
                        Task { await reload() }
                    }
                }
            }
            .alert("의류를 삭제할까요?", isPresented: deleteConfirmationBinding) {
                Button("삭제하기", role: .destructive) {
                    if let item = itemPendingDeletion {
                        Task {
                            do { try await removeItem(item) }
                            catch { deletionError = error.localizedDescription }
                        }
                    }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("삭제한 의류는 복구할 수 없습니다.")
            }
            .alert("의류 삭제 실패", isPresented: Binding(
                get: { deletionError != nil },
                set: { if !$0 { deletionError = nil } }
            )) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(deletionError ?? "")
            }
            .alert("카메라를 사용할 수 없습니다", isPresented: cameraErrorBinding) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(cameraErrorMessage ?? "")
            }
            .onAppear { setTabBarVisible(true) }
            .task { await reload() }
            .onChange(of: isTabBarVisible) { _, isVisible in
                rootTabBarVisible.wrappedValue = isVisible
            }
            .task(id: selectedPhotoItem) {
                guard let item = selectedPhotoItem else { return }
                await loadPhotoPickerItem(item)
                if !Task.isCancelled { selectedPhotoItem = nil }
            }
            .onChange(of: activeSheet?.id) { oldID, newID in
                guard newID == nil, let oldID, let itemID = UUID(uuidString: oldID) else { return }
                photoVersions[itemID, default: 0] += 1
                Task { await refreshBackendClothes() }
            }
        }
    }

    @State private var isPhotoPickerPresented = false

    private var bridgedTabBarVisibility: Binding<Bool> {
        Binding(
            get: { isTabBarVisible },
            set: { isVisible in
                setTabBarVisible(isVisible)
            }
        )
    }

    private var cameraErrorBinding: Binding<Bool> {
        Binding(
            get: { cameraErrorMessage != nil },
            set: { isPresented in
                if isPresented == false {
                    cameraErrorMessage = nil
                }
            }
        )
    }

    private var deleteConfirmationBinding: Binding<Bool> {
        Binding(
            get: { itemPendingDeletion != nil },
            set: { isPresented in
                if isPresented == false {
                    itemPendingDeletion = nil
                }
            }
        )
    }

    private var showsFilteredResults: Bool {
        selectedWardrobeID != nil || category != nil || season != nil
            || !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || showsUnworn
    }

    private var displayedItems: [ClosetItem] {
        let tokens = search.split(whereSeparator: \.isWhitespace).map {
            String($0).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
        }
        let cutoff = showsUnworn
            ? Calendar.current.date(byAdding: .month, value: -3, to: .now)
            : nil
        let matches = mergedClosetItems.filter { item in
            if let selectedWardrobeID, item.wardrobeID != selectedWardrobeID { return false }
            if let cutoff, item.timestamp >= cutoff { return false }
            if let category, ClosetBrowseCategory.match(item.category) != category { return false }
            if let season, !season.matches(item.season) { return false }
            if !tokens.isEmpty {
                let searchable = ClosetItemPresentation.searchText(for: item, locale: locale)
                return tokens.allSatisfy { searchable.contains($0) }
            }
            return true
        }
        return sort.ordered(matches, locale: locale)
    }

    private var mergedClosetItems: [ClosetItem] {
        let localItems = items.filter { item in
            item.remoteID.map { !removedRemoteIDs.contains($0) } ?? true
        }
        guard isUsingBackendItems else {
            return localItems
        }

        var merged = localItems.filter { $0.remoteID?.isEmpty != false }
        let cachedByRemoteID = Dictionary(
            localItems.compactMap { item in item.remoteID.map { ($0, item) } },
            uniquingKeysWith: { newest, _ in newest }
        )
        for remoteItem in backendItems {
            guard let id = remoteItem.remoteID, !removedRemoteIDs.contains(id) else { continue }
            if let cached = cachedByRemoteID[id], cached.hasUnsyncedEdit {
                merged.append(cached)
            } else {
                // Server state wins so moves, edits and deletions from other devices are visible.
                merged.append(remoteItem)
            }
        }
        return merged
    }

    private func setTabBarVisible(_ isVisible: Bool) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            isTabBarVisible = isVisible
            rootTabBarVisible.wrappedValue = isVisible
        }
    }

    private func presentCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            cameraErrorMessage = "현재 기기에서는 사진 촬영 기능을 사용할 수 없습니다."
            return
        }

        activeSheet = .camera
    }

    private func presentPhotoLibrary() {
        selectedPhotoItem = nil
        activeSheet = nil
        isPhotoPickerPresented = true
    }

    private func loadPhotoPickerItem(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled,
              let image = await Task.detached(priority: .userInitiated, operation: {
                  UIImage(data: data)
              }).value else { return }
        await presentDownsampledUploadSheet(with: image)
    }

    private func prepareAndPresentUploadSheet(with image: UIImage) {
        Task {
            await presentDownsampledUploadSheet(with: image)
        }
    }

    @MainActor
    private func presentDownsampledUploadSheet(with image: UIImage) async {
        let downsampledImage = await image.downsampledInBackground(maxPixelSize: 512)
        if !Task.isCancelled { presentUploadSheet(with: downsampledImage) }
    }

    private func presentUploadSheet(with image: UIImage) {
        let uploadImage = UploadImage(image: image)

        if activeSheet == nil {
            activeSheet = .upload(uploadImage)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                activeSheet = .upload(uploadImage)
            }
        }
    }

    @MainActor
    private func removeItem(_ item: ClosetItem) async throws {
        guard deletionInProgress == nil else { throw URLError(.resourceUnavailable) }
        deletionInProgress = item.id
        defer { deletionInProgress = nil }
        if let remoteID = item.remoteID, !remoteID.isEmpty {
            try await BackendClothesService.removeFromCloset(clothingID: remoteID)
            removedRemoteIDs.insert(remoteID)
            backendItems.removeAll { $0.remoteID == remoteID }
            for cached in items where cached.remoteID == remoteID {
                modelContext.delete(cached)
            }
        } else {
            modelContext.delete(item)
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    @MainActor
    private func reload() async {
        async let wardrobeUpdate: Void = refreshWardrobes()
        await refreshBackendClothes()
        await wardrobeUpdate
    }

    @MainActor
    private func refreshBackendClothes() async {
        let generation = UUID()
        refreshGeneration = generation
        isLoading = true
        defer {
            if generation == refreshGeneration { isLoading = false }
        }
        do {
            let fetchedItems = try await BackendClothesService.fetchClothes()
            guard generation == refreshGeneration, !Task.isCancelled else { return }
            backendItems = fetchedItems
            isUsingBackendItems = true
            loadFailed = false
        } catch {
            guard generation == refreshGeneration, !Task.isCancelled else { return }
            loadFailed = true
        }
    }

    @MainActor
    private func refreshWardrobes() async {
        do {
            let fetched = try await WardrobeBackendService.fetchWardrobes()
            guard !Task.isCancelled else { return }
            wardrobes = fetched
            if let selectedWardrobeID, !fetched.contains(where: { $0.id == selectedWardrobeID }) {
                self.selectedWardrobeID = nil
            }
            wardrobeErrorMessage = nil
        } catch {
            print("[ClosetView] Backend wardrobes fetch failed: \(error.localizedDescription)")
            guard !Task.isCancelled else { return }
            wardrobeErrorMessage = "옷장 목록을 불러오지 못했습니다. 저장 시 기본 옷장으로 연결됩니다."
        }
    }

}

private enum ClosetActiveSheet: Identifiable {
    case camera
    case upload(UploadImage)
    case detail(ClosetItem)
    case wardrobes

    var id: String {
        switch self {
        case .camera:
            return "camera"
        case .upload(let uploadImage):
            return uploadImage.id.uuidString
        case .detail(let item):
            return item.id.uuidString
        case .wardrobes:
            return "wardrobes"
        }
    }
}

private struct UploadImage {
    let id = UUID()
    let image: UIImage
}

enum ClosetItemEditOptions {
    static let categories = ClosetBrowseCategory.allCases.map(\.rawValue)

    static let seasons = [
        "spring",
        "summer",
        "fall",
        "winter",
    ]
}

private enum AnalysisRequestState {
    case idle
    case loading
    case saved(LocalizedStringKey)
    case success(AnalysisResponse)
    case failure(LocalizedStringKey)
}

private struct ClothesUploadView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var analysisState: AnalysisRequestState = .idle
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var selectedColor = ""
    @State private var details = ClosetRegistrationDetails()
    @State private var replacement: PhotosPickerItem?
    @State private var replacingPhoto = false
    @State private var replacementFailed = false
    @State private var manuallySelectedColor = false
    @State private var prepared: PreparedGarmentPhoto?
    private let analysisEnabled = BackendClothesService.isAIAnalysisEnabled
    private var saving: Bool {
        if case .loading = analysisState { return true }
        return false
    }
    @State private var imageDataForSaving: Data
    @State private var selectedCategoryHint = ""
    private var missingField: LocalizedStringKey? {
        details.missingField(category: selectedCategoryHint, color: selectedColor)
    }
    @State private var selectedWardrobeSelection = ""
    @State private var serverClothingID: String?
    @State private var backendImagePath: String?
    @State private var backendImageURL: String?
    @State private var localItem: ClosetItem?

    @State private var image: UIImage
    let wardrobes: [BackendWardrobeRow]
    private let analysisService = AnalysisService()

    init(image: UIImage, selectedWardrobeID: String?, wardrobes: [BackendWardrobeRow]) {
        _image = State(initialValue: image)
        self.wardrobes = wardrobes
        _selectedWardrobeSelection = State(initialValue: selectedWardrobeID ?? wardrobes.first(where: \.isDefault)?.id ?? "")
        _imageDataForSaving = State(initialValue: Data())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    imagePreview
                    if case .idle = analysisState {
                        if prepared == nil || replacingPhoto {
                            ProgressView("배경 제거 중")
                        } else if prepared?.cutoutPNG != nil {
                            Label("배경 제거 완료", systemImage: "checkmark.circle")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("배경을 분리하지 못해 원본 사진을 사용해요.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }

                    switch analysisState {
                    case .idle:
                        ClosetRegistrationFields(
                            details: $details, category: $selectedCategoryHint,
                            color: Binding(get: { selectedColor }, set: {
                                selectedColor = $0
                                manuallySelectedColor = true
                            }),
                            wardrobe: $selectedWardrobeSelection, wardrobes: wardrobes, accent: prepared?.colors.accent
                        )
                    case .loading:
                        loadingView
                    case .saved(let message):
                        savedView(message: message)
                    case .success(let analysisResponse):
                        AnalysisResultView(
                            result: analysisResponse.analysis,
                            initialName: details.displayName,
                            imageData: imageDataForSaving,
                            serverClothingID: serverClothingID,
                            backendImagePath: backendImagePath
                        )
                    case .failure(let message):
                        failureView(message: message)
                    }
                }
                .padding(.horizontal, FitcommitDesign.horizontalPadding)
                .padding(.vertical, 10)
                .fitResponsiveContent()
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if case .idle = analysisState {
                    VStack(spacing: 6) {
                        if let missingField {
                            Text(missingField).font(.footnote).foregroundStyle(.secondary)
                        }
                        Button("옷장에 저장") {
                            Task { await registerClothing() }
                        }
                        .buttonStyle(FitPrimaryButtonStyle())
                        .disabled(missingField != nil || replacingPhoto || prepared == nil)
                    }
                    .padding(.horizontal, FitcommitDesign.horizontalPadding)
                    .padding(.vertical, 10)
                    .fitResponsiveContent()
                    .background(FitcommitDesign.canvas)
                    .overlay(alignment: .top) { Divider() }
                }
            }
            .background(FitcommitDesign.canvas.ignoresSafeArea())
            .tint(FitcommitDesign.primary)
            .fitLocalizedNavigationTitle("옷 등록")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") {
                        dismiss()
                    }
                    .disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
            .task(id: replacement) {
                guard let replacement else { return }
                replacingPhoto = true
                defer { if self.replacement == replacement { replacingPhoto = false } }
                guard let data = try? await replacement.loadTransferable(type: Data.self),
                      !Task.isCancelled,
                      let photo = await Task.detached(priority: .userInitiated, operation: {
                          UIImage(data: data)
                      }).value else {
                    if !Task.isCancelled { replacementFailed = true }
                    return
                }
                let next = await photo.downsampledInBackground(maxPixelSize: 512)
                let result = await next.prepareGarmentPhoto()
                guard !Task.isCancelled else { return }
                image = next
                prepared = result
                if !manuallySelectedColor { selectedColor = result.colors.main }
            }
            .alert("사진을 불러오지 못했어요", isPresented: $replacementFailed) {
                Button("확인", role: .cancel) {}
            }
            .task {
                let original = image
                guard prepared == nil else { return }
                let result = await original.prepareGarmentPhoto()
                guard !Task.isCancelled, image === original else { return }
                prepared = result
                if !manuallySelectedColor { selectedColor = result.colors.main }
            }
        }
    }

    private var imagePreview: some View {
        let height: CGFloat = verticalSizeClass == .compact ? 116 : 154
        return Image(uiImage: prepared?.preview ?? image)
            .resizable()
            .scaledToFit()
            .padding(10)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .accessibilityLabel("등록할 옷 사진")
            .fitSurfaceCard()
            .overlay(alignment: .bottomTrailing) {
                if case .idle = analysisState {
                    PhotosPicker(selection: $replacement, matching: .images) {
                        Label("사진 변경", systemImage: "camera")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 34)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(FitcommitDesign.border))
                            .padding(6)
                            .contentShape(Rectangle())
                    }
                    .disabled(replacingPhoto)
                    .padding(4)
                }
            }
            .overlay {
                if replacingPhoto { ProgressView().padding().background(.regularMaterial, in: Circle()) }
            }
    }

    private var loadingView: some View {
        ProgressView("옷장에 저장하고 있어요")
            .frame(maxWidth: .infinity)
            .padding(20)
            .fitSurfaceCard()
    }

    private func savedView(message: LocalizedStringKey) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(.green)

            Text("저장 완료")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                dismiss()
            } label: {
                Text("옷장으로 돌아가기")
            }
            .buttonStyle(FitPrimaryButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .fitSurfaceCard()
    }

    private func failureView(message: LocalizedStringKey) -> some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.orange)
                    .frame(width: 42, height: 42)
                    .background(Color.orange.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 6) {
                    Text("저장 준비에 실패했어요")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            Button {
                Task {
                    await registerClothing()
                }
            } label: {
                Label("저장 다시 시도", systemImage: "arrow.clockwise")
            }
            .buttonStyle(FitPrimaryButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.orange.opacity(0.22), lineWidth: 1)
        }
    }

    @MainActor
    private func registerClothing() async {
        guard !saving, !replacingPhoto, prepared != nil, missingField == nil else { return }
        analysisState = .loading
        do {
            guard let data = await image.imageDataForClosetStorageInBackground(compressionQuality: 0.82),
                  !data.isEmpty else {
                analysisState = .failure("사진을 준비할 수 없어요. 다른 사진을 선택해 주세요.")
                return
            }
            imageDataForSaving = data
            try saveLocalItem()
            await syncClothingRow()

            guard analysisEnabled else {
                if serverClothingID == nil || backendImageURL?.isEmpty != false {
                    analysisState = .saved("이 기기에 저장했어요. 다른 기기에서는 사진이 보이지 않을 수 있어요.")
                } else {
                    dismiss()
                }
                return
            }

            print("[ClothesUploadView] AI analysis attempt started")
            do {
                let response = try await analysisService.uploadImage(image, categoryHint: selectedCategoryHint)
                print("[ClothesUploadView] AI analysis succeeded")
                let prediction = response.analysis
                let confirmed = AnalysisResult(
                    mainCategory: selectedCategoryHint, subcategory: details.itemType,
                    mainColor: selectedColor, season: details.seasonKeys.joined(separator: "/"),
                    styleTags: details.styleTags.isEmpty ? prediction.styleTags : details.styleTags,
                    confidence: prediction.confidence, method: prediction.method, imageURL: prediction.imageURL
                )
                await markAnalysisCompleted(confirmed)
                analysisState = .success(AnalysisResponse(status: response.status, analysis: confirmed))
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                print("[ClothesUploadView] AI analysis failed: \(message)")
                await markAnalysisFailed(message)
                analysisState = .saved("옷은 저장했어요. 상세 정보는 옷장에서 수정할 수 있어요.")
            }
        } catch {
            analysisState = .failure("옷을 저장하지 못했어요. 다시 시도해 주세요.")
        }
    }

    private var localImageReference: String {
        guard let item = localItem else {
            return "local://pending-\(UUID().uuidString)"
        }
        return "local://\(item.id.uuidString)"
    }

    private var normalizedWardrobeID: String? {
        selectedWardrobeSelection.isEmpty ? nil : selectedWardrobeSelection
    }

    @MainActor
    private func saveLocalItem() throws {
        guard localItem == nil else { return }
        let item = ClosetItem(
            id: UUID(),
            name: details.displayName,
            category: selectedCategoryHint,
            wardrobeID: normalizedWardrobeID,
            subcategory: details.itemType,
            color: selectedColor,
            season: details.seasonKeys.joined(separator: "/"),
            styleTags: details.styleTags,
            confidence: 0,
            imageURL: nil,
            localImagePath: nil,
            imageData: imageDataForSaving,
            timestamp: Date(),
            remoteID: nil,
            syncStatus: "pending_sync",
            syncError: nil,
            analysisStatus: analysisEnabled ? "pending" : "completed",
            analysisMethod: "manual",
            analysisError: nil,
            needsAnalysis: analysisEnabled
        )
        item.localImagePath = "local://\(item.id.uuidString)"
        item.cutoutData = prepared?.cutoutPNG
        item.backgroundRemovalStatus = item.cutoutData == nil ? "failed" : "completed"
        modelContext.insert(item)
        do {
            try modelContext.save()
            localItem = item
        } catch {
            modelContext.delete(item)
            throw error
        }
    }

    @MainActor
    private func syncClothingRow() async {
        guard serverClothingID == nil else {
            return
        }
        guard BackendClothesService.isConfigured,
              let userID = BackendClothesService.configuredUserID else {
            localItem?.syncStatus = "local_only"
            localItem?.syncError = nil
            try? modelContext.save()
            print("[ClothesUploadView] Backend save skipped: Backend config missing")
            return
        }

        var imagePath = backendImagePath ?? localImageReference
        var imageURL = backendImageURL ?? ""

        if backendImagePath == nil, imageDataForSaving.isEmpty == false {
            do {
                print("[ClothesUploadView] Backend /clothes/upload request started")
                let upload = try await BackendClothesService.uploadImage(
                    imageData: imageDataForSaving,
                    userID: userID,
                    mainCategory: selectedCategoryHint
                )
                imagePath = upload.imagePath
                imageURL = upload.imageURL
                backendImagePath = upload.imagePath
                backendImageURL = upload.imageURL
                localItem?.imageURL = upload.imageURL
                print("[ClothesUploadView] Storage upload succeeded path=\(upload.imagePath)")
            } catch {
                print("[ClothesUploadView] Storage upload failed, falling back to local image reference: \(error.localizedDescription)")
            }
        }

        // Upload the original first. Failure of the optional PNG must not block registration.
        var cutout: BackendClothesUploadResponse?
        if let png = prepared?.cutoutPNG, !imagePath.hasPrefix("local://") {
            cutout = try? await BackendClothesService.uploadImage(
                imageData: png, userID: userID, mainCategory: selectedCategoryHint, cutout: true
            )
        }
        backendImagePath = imagePath
        localItem?.localImagePath = localImageReference
        print("[ClothesUploadView] Backend /clothes request started")
        do {
            let row = try await BackendClothesService.create(
                BackendClothesPayload(
                    userID: userID,
                    wardrobeID: normalizedWardrobeID,
                    mainCategory: selectedCategoryHint,
                    subcategory: localItem?.subcategory.isEmpty == false ? localItem?.subcategory : nil,
                    mainColor: localItem?.color,
                    season: details.seasonKeys,
                    styleTags: details.styleTags,
                    imageURL: imageURL,
                    imagePath: imagePath,
                    localImagePath: localImageReference,
                    backgroundRemovedImagePath: cutout?.imagePath,
                    backgroundRemovedImageURL: cutout?.imageURL,
                    backgroundRemovalStatus: cutout == nil ? "failed" : "completed",
                    backgroundRemovalError: nil,
                    confidence: nil,
                    analysisMethod: "manual",
                    analysisStatus: analysisEnabled ? "pending" : "completed",
                    analysisError: nil,
                    analyzedAt: nil,
                    needsAnalysis: analysisEnabled,
                    syncStatus: "synced",
                    memo: analysisEnabled ? "created_before_ai_analysis" : nil,
                    displayName: localItem?.name
                )
            )
            serverClothingID = row.id
            localItem?.remoteID = row.id
            localItem?.wardrobeID = row.wardrobeID ?? normalizedWardrobeID
            localItem?.imageURL = row.imageURL ?? backendImageURL
            if let localItem {
                localItem.backgroundRemovedImagePath = cutout?.imagePath
                localItem.backgroundRemovedImageURL = cutout?.imageURL
                localItem.recordCreatedPhoto(path: row.imagePath ?? backendImagePath)
            }
            try? modelContext.save()
            print("[ClothesUploadView] Backend save succeeded id=\(row.id ?? "unknown")")
        } catch {
            localItem?.syncStatus = "sync_failed"
            localItem?.syncError = error.localizedDescription
            try? modelContext.save()
            print("[ClothesUploadView] Backend save failed, local item retained: \(error.localizedDescription)")
        }
    }

    @MainActor
    private func markAnalysisCompleted(_ result: AnalysisResult) async {
        localItem?.category = result.mainCategory
        localItem?.subcategory = result.subcategory
        localItem?.color = result.mainColor
        localItem?.season = result.season
        localItem?.styleTags = result.styleTags
        localItem?.confidence = result.confidence
        localItem?.imageURL = result.imageURL ?? backendImageURL
        localItem?.analysisStatus = "completed"
        localItem?.analysisError = nil
        localItem?.needsAnalysis = false
        try? modelContext.save()

        guard let serverClothingID else { return }
        do {
            _ = try await BackendClothesService.update(
                clothingID: serverClothingID,
                payload: BackendClothesUpdatePayload(
                    wardrobeID: nil,
                    mainCategory: result.mainCategory,
                    subcategory: result.subcategory.isEmpty ? nil : result.subcategory,
                    mainColor: result.mainColor,
                    season: seasonValues(from: result.season),
                    styleTags: result.styleTags,
                    imageURL: result.imageURL ?? backendImageURL,
                    imagePath: backendImagePath,
                    localImagePath: backendImagePath,
                    backgroundRemovedImagePath: nil,
                    backgroundRemovedImageURL: nil,
                    backgroundRemovalStatus: nil,
                    backgroundRemovalError: nil,
                    confidence: result.confidence,
                    analysisMethod: result.method,
                    analysisStatus: "completed",
                    analysisError: "",
                    analyzedAt: Date(),
                    needsAnalysis: false,
                    syncStatus: "synced",
                    memo: "ai_analysis_completed",
                    displayName: localItem?.name
                )
            )
        } catch {
            print("[ClothesUploadView] Failed to mark completed: \(error.localizedDescription)")
        }
    }

    @MainActor
    private func markAnalysisFailed(_ message: String) async {
        localItem?.analysisStatus = "failed"
        localItem?.analysisError = message
        localItem?.needsAnalysis = true
        try? modelContext.save()

        guard let serverClothingID else { return }
        do {
            _ = try await BackendClothesService.update(
                clothingID: serverClothingID,
                payload: BackendClothesUpdatePayload(
                    wardrobeID: nil,
                    mainCategory: nil,
                    subcategory: nil,
                    mainColor: nil,
                    season: nil,
                    styleTags: nil,
                    imageURL: backendImageURL,
                    imagePath: backendImagePath,
                    localImagePath: backendImagePath,
                    backgroundRemovedImagePath: nil,
                    backgroundRemovedImageURL: nil,
                    backgroundRemovalStatus: nil,
                    backgroundRemovalError: nil,
                    confidence: nil,
                    analysisMethod: nil,
                    analysisStatus: "failed",
                    analysisError: message,
                    analyzedAt: nil,
                    needsAnalysis: true,
                    syncStatus: "synced",
                    memo: "ai_analysis_failed"
                )
            )
        } catch {
            print("[ClothesUploadView] Failed to mark failed: \(error.localizedDescription)")
        }
    }

    private func seasonValues(from season: String) -> [String] {
        switch season {
        case "Spring/Summer":
            return ["spring", "summer"]
        case "Fall/Winter":
            return ["fall", "winter"]
        case "All-Season":
            return ["spring", "summer", "fall", "winter"]
        default:
            return season
                .split(separator: "/")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { $0.isEmpty == false }
        }
    }

}

private struct ClothingDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var item: ClosetItem
    @State private var draft: ClosetEditDraft
    let wardrobes: [BackendWardrobeRow]
    let onSaved: @MainActor (ClosetItem) -> Void
    let onDelete: @MainActor () async throws -> Void
    @State private var isShowingDeleteAlert = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var isSaving = false
    @State private var isDeleting = false
    @State private var isRemovingBackground = false
    @State private var saveMessage: String?
    @State private var editError: LocalizedStringKey?
    private var busy: Bool { isDeleting || isSaving || isRemovingBackground || loadingPhoto }

    init(item: ClosetItem, wardrobes: [BackendWardrobeRow],
         onSaved: @escaping @MainActor (ClosetItem) -> Void,
         onDelete: @escaping @MainActor () async throws -> Void) {
        self.wardrobes = wardrobes
        self.onSaved = onSaved
        self.onDelete = onDelete
        _item = State(initialValue: item)
        _draft = State(initialValue: ClosetEditDraft(item, defaultWardrobe: wardrobes.first(where: \.isDefault)?.id ?? ""))
    }

    // Keep downloaded originals in the detail sheet, not every visited SwiftData row.
    @State private var downloadedCutout: Data?
    @State private var downloadedOriginal: Data?
    private var previewData: Data {
        if let photo = draft.photo { return draft.cutout ?? photo }
        return item.cutoutData ?? downloadedCutout ?? detailData
    }
    private var detailData: Data {
        draft.photo ?? (item.imageData.isEmpty ? downloadedOriginal ?? Data() : item.imageData)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DataPreview(data: previewData, edge: 360) { image in
                        if let image {
                            HStack {
                                Spacer()
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 180)
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                Spacer()
                            }
                        }
                    }

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label("사진 변경", systemImage: "photo.on.rectangle.angled")
                    }
                }

                Section("기본 정보") {
                    TextField("옷 이름", text: $draft.name)

                    if wardrobes.isEmpty == false {
                        Picker("옷장", selection: $draft.wardrobe) {
                            if !wardrobes.contains(where: \.isDefault) {
                                Text("기본 옷장").tag("")
                            }
                            ForEach(wardrobes) { wardrobe in
                                Text(wardrobe.isDefault ? "\(wardrobe.name) · 기본" : wardrobe.name).tag(wardrobe.id)
                            }
                        }
                    }

                    Picker("카테고리", selection: $draft.category) {
                        ForEach(ClosetItemEditOptions.categories, id: \.self) { category in
                            Text(ClosetBrowseCategory(rawValue: category)?.title ?? "미분류").tag(category)
                        }
                    }

                    TextField("세부 종류", text: $draft.subcategory)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    ClosetColorPicker(selection: $draft.color)
                }

                Section("계절") {
                    ForEach(ClosetItemEditOptions.seasons, id: \.self) { season in
                        Toggle(isOn: seasonBinding(for: season)) {
                            Label(ClosetBrowseSeason(rawValue: season)?.title ?? "계절", systemImage: seasonIconName(for: season))
                        }
                    }
                }

                Section("상태") {
                    if BackendClothesService.isAIAnalysisEnabled {
                        LabeledContent("분석 상태", value: analysisStatusLabel(item.analysisStatus))
                    }
                    LabeledContent("동기화 상태", value: syncStatusLabel(item.syncStatus))
                    LabeledContent("배경 제거", value: backgroundRemovalStatusLabel(item.backgroundRemovalStatus))
                    if let error = item.backgroundRemovalError, error.isEmpty == false {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    if let saveMessage {
                        Text(saveMessage)
                            .font(.footnote)
                            .foregroundStyle(item.syncStatus == "sync_failed" ? .orange : .secondary)
                    }
                }

                Section("배경 제거") {
                    Button {
                        Task {
                            await removeBackgroundAndUpload()
                        }
                    } label: {
                        Label(isRemovingBackground ? "배경 제거 중" : "배경 제거 다시 시도", systemImage: "wand.and.sparkles")
                    }
                    .disabled(item.remoteID == nil || draft.photo != nil || item.hasUnsyncedEdit)

                    Text("배경 제거는 선택 기능입니다. 실패해도 원본 이미지와 옷 데이터는 유지됩니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button {
                        isShowingDeleteAlert = true
                    } label: {
                        Label("의류데이터 삭제하기", systemImage: "trash")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .foregroundStyle(.red)
                    }
                }
            }
            .fitFormBackground()
            .tint(FitcommitDesign.primary)
            .fitLocalizedNavigationTitle("의류 정보")
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .alert("저장 상태 확인", isPresented: Binding(
                get: { editError != nil },
                set: { if !$0 { editError = nil } }
            )) {
                Button("확인", role: .cancel) {}
            } message: {
                if let editError { Text(editError) }
            }
            .task(id: item.backgroundRemovedImagePath) {
                downloadedCutout = nil
                guard item.cutoutData == nil, let path = item.backgroundRemovedImagePath, !path.isEmpty,
                      let data = await ImagePreviews.shared.original(path: path), !Task.isCancelled else { return }
                downloadedCutout = data
            }
            .task(id: item.localImagePath) {
                guard item.imageData.isEmpty, let path = item.localImagePath,
                      let data = await ImagePreviews.shared.original(path: path),
                      !Task.isCancelled, item.imageData.isEmpty else { return }
                downloadedOriginal = data
            }
            .navigationBarTitleDisplayMode(.inline)
            .task(id: selectedPhotoItem) {
                await loadChangedPhoto(selectedPhotoItem)
            }
            .alert("의류를 삭제할까요?", isPresented: $isShowingDeleteAlert) {
                Button("삭제하기", role: .destructive) {
                    Task { await deleteItem() }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("삭제한 의류는 복구할 수 없습니다.")
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기") {
                        dismiss()
                    }
                    .disabled(busy)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await saveAndDismiss()
                        }
                    } label: {
                        Text(isSaving ? "저장 중" : "수정 완료")
                            .foregroundStyle(.primary)
                    }
                    .fontWeight(.semibold)
                    .disabled(busy)
                }
            }
        }
    }

    @MainActor
    private func saveAndDismiss() async {
        guard !busy else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            item = try draft.persist(item, in: modelContext)
            if draft.photo != nil { downloadedCutout = nil }
            draft.photo = nil
            draft.cutout = nil
        } catch {
            editError = "옷을 저장하지 못했어요. 다시 시도해 주세요."
            return
        }
        guard item.remoteID?.isEmpty == false else {
            dismiss()
            return
        }

        do {
            try await ClosetEditSync.send(item, upload: { data, category in
                guard let userID = BackendClothesService.configuredUserID else {
                    throw URLError(.userAuthenticationRequired)
                }
                return try await BackendClothesService.uploadImage(
                    imageData: data, userID: userID, mainCategory: category
                )
            }, update: { id, payload in
                try await BackendClothesService.update(clothingID: id, payload: payload)
            })
        } catch {
            item.syncStatus = "sync_failed"
            item.syncError = error.localizedDescription
            do { try modelContext.save() } catch { modelContext.rollback() }
            editError = "수정 내용은 기기에 저장했어요. 서버 동기화에 실패했으니 수정 완료를 다시 눌러 주세요."
            return
        }
        do {
            try modelContext.save()
            onSaved(item)
            dismiss()
        } catch {
            modelContext.rollback()
            editError = "서버에 반영했지만 기기의 동기화 상태를 저장하지 못했어요."
        }
    }

    private func deleteItem() async {
        guard !isDeleting, !isSaving, !isRemovingBackground else { return }
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await onDelete()
            dismiss()
        } catch {
            saveMessage = "의류 삭제에 실패했습니다. 연결 상태를 확인한 뒤 다시 시도해 주세요."
        }
    }

    private func seasonIconName(for season: String) -> String {
        switch season {
        case "spring":
            return "sun.max.fill"
        case "summer":
            return "thermometer.sun.fill"
        case "fall":
            return "leaf.fill"
        case "winter":
            return "snowflake"
        default:
            return "circle.lefthalf.filled"
        }
    }

    private func seasonBinding(for season: String) -> Binding<Bool> {
        Binding {
            draft.seasons.contains(season)
        } set: { isSelected in
            if isSelected {
                draft.seasons.insert(season)
            } else {
                draft.seasons.remove(season)
            }
        }
    }

    private func loadChangedPhoto(_ photoItem: PhotosPickerItem?) async {
        guard let photoItem else { return }
        loadingPhoto = true
        defer { loadingPhoto = false }
        guard let data = try? await photoItem.loadTransferable(type: Data.self),
              !Task.isCancelled, let image = UIImage(data: data),
              let jpegData = await image.jpegDataInBackground(compressionQuality: 0.82) else {
            if !Task.isCancelled { editError = "사진을 불러오지 못했어요. 다른 사진을 골라주세요." }
            return
        }
        guard !Task.isCancelled else { return }
        let sample = await image.downsampledInBackground(maxPixelSize: 512).prepareGarmentPhoto()
        guard !Task.isCancelled else { return }
        draft.photo = jpegData
        draft.cutout = sample.cutoutPNG
        if draft.color.isEmpty { draft.color = sample.colors.main }
    }

    @MainActor
    private func removeBackgroundAndUpload() async {
        guard let remoteID = item.remoteID, remoteID.isEmpty == false else {
            saveMessage = "서버에 먼저 저장된 의류만 배경 제거 이미지를 업로드할 수 있습니다."
            return
        }
        guard let userID = BackendClothesService.configuredUserID else {
            saveMessage = "테스트 user_id 설정이 없어 배경 제거 이미지를 업로드할 수 없습니다."
            return
        }
        guard let originalImage = UIImage(data: detailData) else {
            saveMessage = "원본 이미지를 읽을 수 없습니다."
            return
        }

        isRemovingBackground = true
        item.backgroundRemovalStatus = "pending"
        item.backgroundRemovalError = nil
        try? modelContext.save()

        do {
            guard #available(iOS 17.0, *) else {
                throw VisionImageServiceError.renderedImageUnavailable
            }
            let removedImage = try await VisionImageService.shared.removeBackground(from: originalImage)
            let encoded = await Task.detached { removedImage.pngData() }.value
            guard let pngData = encoded else {
                throw VisionImageServiceError.renderedImageUnavailable
            }
            let upload = try await BackendClothesService.uploadImage(
                imageData: pngData,
                userID: userID,
                mainCategory: item.category,
                cutout: true
            )
            let row = try await BackendClothesService.update(
                clothingID: remoteID,
                payload: BackendClothesUpdatePayload(
                    wardrobeID: nil,
                    mainCategory: nil,
                    subcategory: nil,
                    mainColor: nil,
                    season: nil,
                    styleTags: nil,
                    imageURL: nil,
                    imagePath: nil,
                    localImagePath: nil,
                    backgroundRemovedImagePath: upload.imagePath,
                    backgroundRemovedImageURL: upload.imageURL,
                    backgroundRemovalStatus: "completed",
                    backgroundRemovalError: nil,
                    confidence: nil,
                    analysisMethod: nil,
                    analysisStatus: nil,
                    analysisError: nil,
                    analyzedAt: nil,
                    needsAnalysis: nil,
                    syncStatus: "synced",
                    memo: "background_removed_image_uploaded"
                )
            )
            item.cutoutData = pngData
            item.backgroundRemovedImagePath = row.backgroundRemovedImagePath ?? upload.imagePath
            item.backgroundRemovedImageURL = row.backgroundRemovedImageURL ?? upload.imageURL
            item.backgroundRemovalStatus = row.backgroundRemovalStatus ?? "completed"
            item.backgroundRemovalError = nil
            saveMessage = "배경 제거 이미지가 업로드되었습니다."
        } catch {
            let message = error.localizedDescription
            item.backgroundRemovalStatus = "failed"
            item.backgroundRemovalError = message
            saveMessage = "배경 제거 실패, 원본 이미지로 저장되었습니다."
            do {
                _ = try await BackendClothesService.update(
                    clothingID: remoteID,
                    payload: BackendClothesUpdatePayload(
                        wardrobeID: nil,
                        mainCategory: nil,
                        subcategory: nil,
                        mainColor: nil,
                        season: nil,
                        styleTags: nil,
                        imageURL: nil,
                        imagePath: nil,
                        localImagePath: nil,
                        backgroundRemovedImagePath: nil,
                        backgroundRemovedImageURL: nil,
                        backgroundRemovalStatus: "failed",
                        backgroundRemovalError: message,
                        confidence: nil,
                        analysisMethod: nil,
                        analysisStatus: nil,
                        analysisError: nil,
                        analyzedAt: nil,
                        needsAnalysis: nil,
                        syncStatus: "synced",
                        memo: "background_removal_failed"
                    )
                )
            } catch {
                print("[ClothingDetailView] Failed to update background removal failure: \(error.localizedDescription)")
            }
        }

        isRemovingBackground = false
        try? modelContext.save()
    }

    private func analysisStatusLabel(_ value: String) -> String {
        switch value {
        case "completed":
            return "분석 완료"
        case "failed":
            return "분석 실패"
        default:
            return "분석 대기"
        }
    }

    private func syncStatusLabel(_ value: String) -> String {
        switch value {
        case "synced":
            return "서버 동기화 완료"
        case "sync_failed":
            return "서버 동기화 실패"
        case "pending_sync":
            return "서버 동기화 대기"
        default:
            return "기기 저장"
        }
    }

    private func backgroundRemovalStatusLabel(_ value: String) -> String {
        switch value {
        case "completed":
            return "배경 제거 완료"
        case "pending":
            return "배경 제거 대기"
        case "failed":
            return "배경 제거 실패"
        default:
            return "배경 제거 안 함"
        }
    }
}

struct CameraImagePicker: UIViewControllerRepresentable {
    let onImagePicked: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImagePicked: onImagePicked)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        private let onImagePicked: (UIImage) -> Void

        init(onImagePicked: @escaping (UIImage) -> Void) {
            self.onImagePicked = onImagePicked
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                onImagePicked(image)
            } else {
                picker.dismiss(animated: true)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}

private struct WardrobeManagementView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var wardrobes: [BackendWardrobeRow]
    @State private var newName = ""
    @State private var newDescription = ""
    @State private var editingWardrobe: BackendWardrobeRow?
    @State private var editingName = ""
    @State private var editingDescription = ""
    @State private var statusMessage: String?
    @State private var isSaving = false
    let onChanged: () -> Void

    init(wardrobes: [BackendWardrobeRow], onChanged: @escaping () -> Void) {
        _wardrobes = State(initialValue: wardrobes)
        self.onChanged = onChanged
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("새 옷장 만들기") {
                    TextField("옷장 이름", text: $newName)
                    TextField("설명", text: $newDescription)

                    Button {
                        Task {
                            await createWardrobe()
                        }
                    } label: {
                        Label("옷장 생성", systemImage: "plus")
                    }
                    .disabled(isSaving || newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("옷장 목록") {
                    if wardrobes.isEmpty {
                        Text("옷장 목록을 불러오지 못했습니다.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(wardrobes) { wardrobe in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(wardrobe.name)
                                        .font(.headline)
                                    if wardrobe.isDefault {
                                        Text("기본")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(FitcommitDesign.primary.opacity(0.12), in: Capsule())
                                    }
                                    Spacer()
                                }

                                if let description = wardrobe.description, description.isEmpty == false {
                                    Text(description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                HStack {
                                    Button("수정") {
                                        editingWardrobe = wardrobe
                                        editingName = wardrobe.name
                                        editingDescription = wardrobe.description ?? ""
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button("삭제", role: .destructive) {
                                        Task {
                                            await deleteWardrobe(wardrobe)
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(wardrobe.isDefault)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .fitFormBackground()
            .tint(FitcommitDesign.primary)
            .fitLocalizedNavigationTitle("옷장 관리")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") {
                        dismiss()
                    }
                }
            }
            .alert("옷장 수정", isPresented: Binding(get: {
                editingWardrobe != nil
            }, set: { isPresented in
                if isPresented == false {
                    editingWardrobe = nil
                }
            })) {
                TextField("옷장 이름", text: $editingName)
                TextField("설명", text: $editingDescription)
                Button("저장") {
                    Task {
                        await updateWardrobe()
                    }
                }
                Button("취소", role: .cancel) {}
            }
        }
    }

    @MainActor
    private func createWardrobe() async {
        isSaving = true
        defer { isSaving = false }
        do {
            let wardrobe = try await WardrobeBackendService.create(
                name: newName.trimmingCharacters(in: .whitespacesAndNewlines),
                description: newDescription.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            )
            wardrobes.append(wardrobe)
            newName = ""
            newDescription = ""
            statusMessage = "옷장이 생성되었습니다."
            onChanged()
        } catch {
            statusMessage = "옷장 생성 실패: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func updateWardrobe() async {
        guard let editingWardrobe else { return }
        do {
            let updated = try await WardrobeBackendService.update(
                wardrobeID: editingWardrobe.id,
                name: editingName.trimmingCharacters(in: .whitespacesAndNewlines),
                description: editingDescription.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            )
            wardrobes = wardrobes.map { $0.id == updated.id ? updated : $0 }
            self.editingWardrobe = nil
            statusMessage = "옷장이 수정되었습니다."
            onChanged()
        } catch {
            statusMessage = "옷장 수정 실패: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func deleteWardrobe(_ wardrobe: BackendWardrobeRow) async {
        guard wardrobe.isDefault == false else {
            statusMessage = "기본 옷장은 삭제할 수 없습니다."
            return
        }
        do {
            try await WardrobeBackendService.delete(wardrobeID: wardrobe.id)
            wardrobes.removeAll { $0.id == wardrobe.id }
            statusMessage = "옷장이 삭제되었습니다. 포함된 옷은 기본 옷장으로 이동됩니다."
            onChanged()
        } catch {
            statusMessage = "옷장 삭제 실패: \(error.localizedDescription)"
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

#Preview {
    ClosetView()
        .modelContainer(for: ClosetItem.self, inMemory: true)
}
