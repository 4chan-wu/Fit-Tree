import Charts
import SwiftData
import SwiftUI

struct ScanHistoryView: View {
    let accountID: String

    @Query(sort: \BodyProfile.date, order: .reverse) private var profiles: [BodyProfile]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @State private var selectedMetric: MeasurementMetric = .height
    @State private var refreshing = false
    @State private var finishedLoading = false
    @State private var syncFailed = false
    @State private var deleteCandidate: BodyProfile?
    @State private var deleting = false
    @State private var deleteFailed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if syncFailed {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("측정 기록을 동기화하지 못했어요.", systemImage: "icloud.slash")
                            .font(.subheadline.weight(.semibold))
                        Button("다시 시도") { Task { await refresh() } }
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .fitSurfaceCard()
                }

                if let latest = profiles.first {
                    NavigationLink {
                        MeasurementDetailView(profile: latest)
                    } label: {
                        latestCard(latest)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { deleteButton(latest) }

                    if profiles.count > 1 { trendCard }

                    if profiles.count > 1 {
                        Text("이전 측정 기록")
                            .font(.headline)
                            .foregroundStyle(FitcommitDesign.cardTitle)
                            .accessibilityAddTraits(.isHeader)
                        LazyVStack(spacing: 8) {
                            ForEach(profiles.dropFirst()) { profile in
                                NavigationLink {
                                    MeasurementDetailView(profile: profile)
                                } label: {
                                    historyRow(profile)
                                }
                                .buttonStyle(.plain)
                                .contextMenu { deleteButton(profile) }
                            }
                        }
                    }
                } else if !finishedLoading || refreshing {
                    ProgressView("측정 기록을 불러오는 중")
                        .frame(maxWidth: .infinity)
                        .padding(30)
                } else if !syncFailed {
                    ContentUnavailableView(
                        "아직 신체 스캔 기록이 없습니다.",
                        systemImage: "figure.stand",
                        description: Text("내 활동에서 신체 비율을 측정하면 이곳에 기록이 쌓여요.")
                    )
                    .fitSurfaceCard()
                }
            }
            .padding(.horizontal, FitcommitDesign.horizontalPadding)
            .padding(.vertical, 16)
            .fitResponsiveContent()
        }
        .background(FitcommitDesign.canvas.ignoresSafeArea())
        .fitLocalizedNavigationTitle("스캔 히스토리")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .refreshable { await refresh() }
        .confirmationDialog("이 측정 기록을 삭제할까요?", isPresented: deletionPresented,
                            titleVisibility: .visible, presenting: deleteCandidate) { profile in
            Button("삭제", role: .destructive) {
                Task { await delete(profile) }
            }
            Button("취소", role: .cancel) {}
        }
        .alert("측정 기록을 삭제하지 못했어요.", isPresented: $deleteFailed) {
            Button("확인", role: .cancel) {}
        }
    }

    private func latestCard(_ profile: BodyProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Label("최근 측정", systemImage: "figure.stand")
                        .font(.subheadline.weight(.semibold))
                    Text(profile.date.formatted(.dateTime.year().month().day().locale(locale)))
                        .font(.title2.bold())
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward").font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
            }
            MeasurementValuesView(profile: profile, metrics: [.height, .shoulders, .hips], onDarkBackground: true)
            if profile.syncedToServer != true {
                Label("이 기기에 저장됨", systemImage: "iphone")
                    .font(.footnote)
            }
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [FitcommitDesign.primaryDark, Color(red: 0.09, green: 0.15, blue: 0.37)],
                           startPoint: .topTrailing, endPoint: .bottomLeading),
            in: RoundedRectangle(cornerRadius: 22)
        )
    }

    private var trendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("신체 변화 추이")
                .font(.headline)
                .foregroundStyle(FitcommitDesign.cardTitle)
                .accessibilityAddTraits(.isHeader)
            Picker("지표", selection: $selectedMetric) {
                ForEach([MeasurementMetric.height, .shoulders, .hips], id: \.self) { metric in
                    Text(metric.title).tag(metric)
                }
            }
            .pickerStyle(.segmented)
            Chart(Array(profiles.prefix(5).reversed())) { profile in
                LineMark(x: .value("Date", profile.date), y: .value("cm", selectedMetric.centimeters(in: profile)))
                    .symbol(.circle)
                    .foregroundStyle(FitcommitDesign.cardTitle)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 145)
        }
        .padding(16)
        .fitSurfaceCard(cornerRadius: 18)
    }

    private func historyRow(_ profile: BodyProfile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "ruler")
                .font(.headline)
                .foregroundStyle(FitcommitDesign.cardTitle)
                .frame(width: 40, height: 40)
                .background(FitcommitDesign.cardTitle.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(profile.date.formatted(.dateTime.year().month().day().hour().minute().locale(locale)))
                    .font(.subheadline.weight(.semibold))
                Text(profile.measurementShapeTitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if profile.syncedToServer != true {
                    Text("이 기기에 저장됨")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.primary)
        .padding(13)
        .fitSurfaceCard(cornerRadius: 16)
    }

    private func deleteButton(_ profile: BodyProfile) -> some View {
        Button(role: .destructive) { deleteCandidate = profile } label: {
            Label("삭제", systemImage: "trash")
        }
        .disabled(refreshing || deleting)
    }

    private var deletionPresented: Binding<Bool> {
        Binding(get: { deleteCandidate != nil }, set: { if !$0 { deleteCandidate = nil } })
    }

    private func refresh() async {
        guard !refreshing, !deleting else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            try await BodyMeasurementService.refresh(in: modelContext, accountID: accountID)
            syncFailed = false
            finishedLoading = true
        } catch {
            if Task.isCancelled { return }
            syncFailed = true
            finishedLoading = true
        }
    }

    private func delete(_ profile: BodyProfile) async {
        guard !refreshing, !deleting else { return }
        deleting = true
        defer { deleting = false }
        do { try await BodyMeasurementService.delete(profile, in: modelContext, accountID: accountID) }
        catch { deleteFailed = true }
    }
}
