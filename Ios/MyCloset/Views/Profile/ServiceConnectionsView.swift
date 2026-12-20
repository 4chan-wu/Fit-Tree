import Combine
import CoreLocation
import EventKit
import SwiftUI

struct ServiceConnectionsView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage private var weatherConnected: Bool
    @AppStorage private var calendarConnected: Bool
    @StateObject private var locationAccess = ConnectionLocationAccess()
    @State private var calendarAccess = EKEventStore.authorizationStatus(for: .event)
    @State private var calendarStore = EKEventStore()
    @State private var requestingCalendar = false

    init(accountID: String) {
        _weatherConnected = AppStorage(wrappedValue: true, AccountStorage.weatherConnectionKey(userID: accountID))
        _calendarConnected = AppStorage(wrappedValue: false, AccountStorage.calendarConnectionKey(userID: accountID))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                connectionCard(
                    "내 위치 날씨", icon: "cloud.sun",
                    detail: "현재 위치의 날씨와 오늘의 꿀팁을 홈에 표시해요.",
                    connected: weatherConnected, authorized: locationAccess.isAuthorized,
                    requiresSettings: locationAccess.status == .denied || locationAccess.status == .restricted,
                    connect: connectWeather, disconnect: { weatherConnected = false }
                )
                connectionCard(
                    "캘린더", icon: "calendar",
                    detail: "기기 캘린더에 동기화된 오늘의 일정을 홈에 표시해요.",
                    connected: calendarConnected, authorized: calendarAccess == .fullAccess,
                    requiresSettings: calendarAccess == .denied || calendarAccess == .restricted,
                    connect: connectCalendar, disconnect: { calendarConnected = false }
                )
                .disabled(requestingCalendar)
            }
            .padding(.horizontal, FitcommitDesign.horizontalPadding)
            .padding(.vertical, 16)
            .fitResponsiveContent()
        }
        .background(FitcommitDesign.canvas.ignoresSafeArea())
        .fitLocalizedNavigationTitle("서비스 연동")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                calendarAccess = EKEventStore.authorizationStatus(for: .event)
                locationAccess.refresh()
            }
        }
    }

    private func connectionCard(
        _ title: LocalizedStringKey, icon: String, detail: LocalizedStringKey, connected: Bool, authorized: Bool, requiresSettings: Bool,
        connect: @escaping () -> Void, disconnect: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(FitcommitDesign.cardTitle)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(connected ? (authorized ? "연결됨" : "기기 권한 필요") : "연결 해제됨")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)

            let pendingPermission = connected && !authorized
            if !connected || pendingPermission {
                connectionButton(pendingPermission ? (requiresSettings ? "기기 설정 열기" : "권한 허용") : "연결하기",
                                 action: connect)
            }
            if connected {
                connectionButton("연결 해제", action: disconnect)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .fitSurfaceCard(cornerRadius: 18)
    }

    private func connectionButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(FitcommitDesign.primaryDark)
                .padding(.horizontal, 15)
                .frame(minHeight: 44)
                .background(FitcommitDesign.primarySoft, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func connectWeather() {
        weatherConnected = true
        switch locationAccess.status {
        case .notDetermined: locationAccess.request()
        case .denied, .restricted: openSettings()
        default: break
        }
    }

    private func connectCalendar() {
        calendarConnected = true
        switch calendarAccess {
        case .fullAccess: break
        case .notDetermined, .writeOnly:
            requestingCalendar = true
            Task {
                _ = try? await calendarStore.requestFullAccessToEvents()
                calendarAccess = EKEventStore.authorizationStatus(for: .event)
                requestingCalendar = false
            }
        default: openSettings()
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

private final class ConnectionLocationAccess: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var status: CLAuthorizationStatus = .notDetermined
    private let manager = CLLocationManager()

    var isAuthorized: Bool { status == .authorizedAlways || status == .authorizedWhenInUse }

    override init() {
        super.init()
        manager.delegate = self
        refresh()
    }

    func request() { manager.requestWhenInUseAuthorization() }

    func refresh() { status = manager.authorizationStatus }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { refresh() }
}
