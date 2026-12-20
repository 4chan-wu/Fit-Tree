import EventKit
import SwiftUI

struct HomeScheduleCard: View {
    let accountID: String?
    let refresh: Int
    let onChanged: (ScheduleEditorChange) -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var calendarLocale
    @AppStorage private var connected: Bool
    @State private var store = EKEventStore()
    @State private var access = EKEventStore.authorizationStatus(for: .event)
    @State private var events: [ScheduleEvent] = []
    @State private var loading = false
    @State private var requestingAccess = false
    @State private var revision = 0
    @State private var editor: ScheduleEditorTarget?
    @State private var completedChange: ScheduleEditorChange?

    init(accountID: String?, refresh: Int, onChanged: @escaping (ScheduleEditorChange) -> Void) {
        self.accountID = accountID
        self.refresh = refresh
        self.onChanged = onChanged
        _connected = AppStorage(wrappedValue: false, AccountStorage.calendarConnectionKey(userID: accountID ?? "preview"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            scheduleBanner
            scheduleContent
        }
        .fitSurfaceCard(cornerRadius: 22)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .task(id: LoadKey(connected: connected, refresh: refresh, revision: revision)) {
            await loadEvents()
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            if connected, scenePhase == .active { revision += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            revision += 1
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { revision += 1 }
        }
        .sheet(item: $editor, onDismiss: {
            if let change = completedChange {
                completedChange = nil
                revision += 1
                onChanged(change)
            }
        }) { target in
            ScheduleEventEditor(target: target) { change in
                completedChange = change
            }
        }
    }

    private var scheduleBanner: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("오늘의 일정")
                    .font(.title2.bold())
                    .foregroundStyle(FitcommitDesign.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                Text(Date.now.formatted(.dateTime.month().day().weekday(.abbreviated).locale(calendarLocale)))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                if connected && access == .fullAccess {
                    action("일정 추가", icon: "plus") {
                        editor = .new
                    }
                    .padding(.top, 5)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            let artSize: CGFloat = dynamicTypeSize.isAccessibilitySize ? 54 : 68
            ZStack {
                Circle()
                    .fill(.white.opacity(colorScheme == .dark ? 0.08 : 0.34))
                    .overlay { Circle().strokeBorder(.white.opacity(0.38), lineWidth: 1) }
                    .padding(4)
                    .offset(x: 3)
                Image("home_schedule_calendar")
                    .resizable()
                    .scaledToFit()
            }
            .frame(width: artSize, height: artSize)
            .accessibilityHidden(true)
        }
        .frame(minHeight: 98)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background {
            LinearGradient(colors: colorScheme == .dark
                           ? [Color(red: 0.12, green: 0.17, blue: 0.30), Color(red: 0.19, green: 0.27, blue: 0.49)]
                           : [Color(red: 246 / 255, green: 248 / 255, blue: 1),
                              Color(red: 212 / 255, green: 223 / 255, blue: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
    }

    private var scheduleContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !connected {
                Text("기기 캘린더를 연결하면 오늘 일정을 여기서 볼 수 있어요.")
                    .foregroundStyle(.secondary)
                action("캘린더 연결", perform: connect)
                    .disabled(accountID == nil)
            } else if requestingAccess || loading {
                ProgressView("일정을 불러오는 중")
            } else if access != .fullAccess {
                Text("설정에서 캘린더 접근을 허용하면 오늘 일정을 볼 수 있어요.")
                    .foregroundStyle(.secondary)
                action("캘린더 설정 열기") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } else {
                if events.isEmpty {
                    Text("오늘은 등록된 일정이 없어요.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(events) { event in
                        Button {
                            editor = .existing(event.reference)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(event.timeRange(locale: calendarLocale))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(FitcommitDesign.cardTitle)
                                    Text(event.title.isEmpty
                                         ? AppLanguage.text("제목 없는 일정", locale: calendarLocale) : event.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "chevron.forward")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .frame(minHeight: 48)
                            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private func action(_ title: LocalizedStringKey, icon: String? = nil, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).accessibilityHidden(true) }
                Text(title)
            }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(FitcommitDesign.primaryDark)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(FitcommitDesign.primarySoft, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func connect() {
        guard accountID != nil else { return }
        let authorization = EKEventStore.authorizationStatus(for: .event)
        requestingAccess = authorization == .notDetermined || authorization == .writeOnly
        connected = true
        guard requestingAccess else { return }
        Task {
            _ = try? await store.requestFullAccessToEvents()
            requestingAccess = false
            revision += 1
        }
    }

    private func loadEvents() async {
        access = EKEventStore.authorizationStatus(for: .event)
        guard connected, accountID != nil, access == .fullAccess, scenePhase == .active else {
            events = []
            loading = false
            return
        }
        loading = true
        let result = await Task.detached(priority: .userInitiated) { ScheduleEvent.today() }.value
        guard !Task.isCancelled else { return }
        access = EKEventStore.authorizationStatus(for: .event)
        events = access == .fullAccess && scenePhase == .active ? result : []
        PatriHints.updateEvents(events.map(\.title), owner: accountID)
        loading = false
    }

    private struct LoadKey: Equatable {
        let connected: Bool
        let refresh: Int
        let revision: Int
    }
}

private struct ScheduleEvent: Identifiable, Sendable {
    let reference: ScheduleEventReference
    let title: String
    let end: Date
    let allDay: Bool
    var id: ScheduleEventReference { reference }
    nonisolated var start: Date { reference.start }

    func timeRange(locale: Locale) -> String {
        let calendar = Calendar.autoupdatingCurrent
        let dayStyle = Date.FormatStyle().month().day().locale(locale)
        if allDay {
            // The end of an all-day event is the start of the following day.
            let lastDay = max(start, end.addingTimeInterval(-1))
            let allDayLabel = AppLanguage.text("종일", locale: locale)
            if calendar.isDate(start, inSameDayAs: lastDay) { return allDayLabel }
            return "\(start.formatted(dayStyle)) – \(lastDay.formatted(dayStyle)) · \(allDayLabel)"
        }
        let timeStyle = Date.FormatStyle().hour().minute().locale(locale)
        if calendar.isDate(start, inSameDayAs: end) {
            return "\(start.formatted(timeStyle)) – \(end.formatted(timeStyle))"
        }
        let dateTimeStyle = timeStyle.month().day()
        return "\(start.formatted(dateTimeStyle)) – \(end.formatted(dateTimeStyle))"
    }

    nonisolated static func today() -> [ScheduleEvent] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let day = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: .now) else { return [] }
        let store = EKEventStore()
        let predicate = store.predicateForEvents(withStart: day.start, end: day.end, calendars: nil)
        let events = store.events(matching: predicate).compactMap { event -> ScheduleEvent? in
            guard event.status != .canceled, let start = event.startDate, let end = event.endDate,
                  start < day.end, end > day.start || start >= day.start,
                  event.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true
            else { return nil }
            let reference = ScheduleEventReference(itemID: event.calendarItemIdentifier,
                                                   calendarID: event.calendar.calendarIdentifier,
                                                   start: start)
            return ScheduleEvent(reference: reference,
                                 title: event.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                                 end: end,
                                 allDay: event.isAllDay)
        }.sorted {
            if $0.start != $1.start { return $0.start > $1.start }
            if $0.end != $1.end { return $0.end > $1.end }
            return $0.reference.itemID < $1.reference.itemID
        }
        return Array(events.prefix(3))
    }
}
