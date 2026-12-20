import EventKit
import SwiftUI

struct ScheduleEventReference: Hashable, Sendable {
    let itemID: String
    let calendarID: String
    let start: Date

    nonisolated func resolve(in store: EKEventStore) -> EKEvent? {
        guard let calendar = store.calendar(withIdentifier: calendarID) else { return nil }
        // Query the displayed occurrence. An identifier lookup alone can return the series' first event.
        let predicate = store.predicateForEvents(withStart: start.addingTimeInterval(-1),
                                                 end: start.addingTimeInterval(1), calendars: [calendar])
        return store.events(matching: predicate).first {
            $0.calendarItemIdentifier == itemID && $0.startDate == start && $0.status != .canceled
        }
    }

    nonisolated func delete() throws {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw DeletionError.unavailable }
        let store = EKEventStore()
        guard let event = resolve(in: store), event.calendar.allowsContentModifications else {
            throw DeletionError.unavailable
        }
        try store.remove(event, span: .thisEvent, commit: true)
    }

    private enum DeletionError: Error { case unavailable }
}

enum ScheduleEditorTarget: Identifiable, Hashable, Sendable {
    case new
    case existing(ScheduleEventReference)

    var id: Self { self }
}

enum ScheduleEditorChange: Sendable {
    case saved
    case deleted

    var message: String {
        switch self {
        case .saved: return "일정을 저장했어요."
        case .deleted: return "일정을 삭제했어요."
        }
    }

    var failureTitle: LocalizedStringKey {
        switch self {
        case .saved: return "일정을 저장하지 못했어요"
        case .deleted: return "일정을 삭제하지 못했어요"
        }
    }
}

struct ScheduleEventEditor: View {
    let target: ScheduleEditorTarget
    let onChanged: (ScheduleEditorChange) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var setup: ScheduleEditorSetup?
    @State private var draft = ScheduleEventFields()
    @State private var calendarID = ""
    @State private var loading = true
    @State private var updating = false
    @State private var confirmingDeletion = false
    @State private var changeFailed = false
    @State private var failedChange: ScheduleEditorChange = .saved

    private enum Field: Hashable { case title, location, companion, notes }

    private var canSave: Bool {
        setup?.editable == true && !calendarID.isEmpty && !updating &&
            !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.end > draft.start
    }

    var body: some View {
        NavigationStack {
            Group {
                if let setup {
                    editorForm(setup)
                } else if loading {
                    ProgressView("일정을 불러오는 중")
                } else {
                    ContentUnavailableView("일정을 불러오지 못했어요.", systemImage: "calendar",
                                           description: Text("캘린더 권한과 일정이 남아 있는지 확인해 주세요."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .fitFormBackground()
            .fitLocalizedNavigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .tint(FitcommitDesign.primary)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(setup?.editable == false ? "닫기" : "취소") { dismiss() }.disabled(updating)
                }
                if setup?.editable == true {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("저장", action: save)
                            .fontWeight(.semibold)
                            .disabled(!canSave)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("완료") { focusedField = nil }
                }
            }
            .task { await load() }
            .alert("이 일정을 삭제할까요?", isPresented: $confirmingDeletion) {
                Button("취소", role: .cancel) {}
                Button("삭제", role: .destructive, action: delete)
            } message: {
                Text("기기 캘린더에서 이 일정이 삭제돼요.")
            }
            .alert(failedChange.failureTitle, isPresented: $changeFailed) {
                Button("확인", role: .cancel) {}
            } message: {
                Text("캘린더 권한과 일정이 남아 있는지 확인하고 다시 시도해 주세요.")
            }
        }
        .interactiveDismissDisabled(updating)
    }

    private var navigationTitle: String {
        switch target {
        case .new: return "일정 추가"
        case .existing: return setup?.editable == false ? "일정 상세" : "일정 편집"
        }
    }

    private func editorForm(_ setup: ScheduleEditorSetup) -> some View {
        Form {
            Section("일정 정보") {
                entry("제목 (필수)", placeholder: "일정 제목을 입력해 주세요",
                      text: $draft.title, field: .title, next: .location)
                entry("장소", placeholder: "장소를 입력해 주세요", text: $draft.location, field: .location, next: .companion)
                entry("함께할 사람", placeholder: "이름을 입력해 주세요", text: $draft.companion, field: .companion, next: .notes)
            }
            .disabled(!setup.editable || updating)

            Section("날짜 및 시간") {
                DatePicker("시작", selection: startSelection, displayedComponents: dateComponents)
                DatePicker("종료", selection: endSelection, displayedComponents: dateComponents)
                if draft.end <= draft.start {
                    Text("종료 시간을 시작 시간보다 늦게 설정해 주세요.")
                        .foregroundStyle(.red)
                }
            }
            .disabled(!setup.editable || updating)

            Section("내용") {
                TextField("메모 또는 일정 내용", text: $draft.notes, axis: .vertical)
                    .accessibilityLabel("내용")
                    .lineLimit(3...6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focused($focusedField, equals: .notes)
            }
            .disabled(!setup.editable || updating)

            Section {
                if let calendarName = setup.originalCalendarName {
                    LabeledContent("캘린더", value: calendarName)
                    if !setup.editable {
                        Text("이 캘린더의 일정은 읽기 전용이에요.")
                            .foregroundStyle(.secondary)
                    }
                } else if setup.calendars.isEmpty {
                    Text("저장할 수 있는 캘린더가 없어요.")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("저장할 캘린더", selection: $calendarID) {
                        ForEach(setup.calendars) { calendar in
                            Text(calendar.name).tag(calendar.id)
                        }
                    }
                    .disabled(updating)
                }
            }

            if setup.editable, case .existing = target {
                Section {
                    Button("일정 삭제", role: .destructive) {
                        focusedField = nil
                        confirmingDeletion = true
                    }
                    .disabled(updating)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func entry(_ label: LocalizedStringKey, placeholder: LocalizedStringKey,
                       text: Binding<String>, field: Field, next: Field) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .accessibilityHidden(true)
            TextField(placeholder, text: text)
                .accessibilityLabel(label)
                .textFieldStyle(.plain)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .focused($focusedField, equals: field)
                .submitLabel(.next)
                .onSubmit { focusedField = next }
        }
    }

    private var dateComponents: DatePickerComponents { setup?.allDay == true ? .date : [.date, .hourAndMinute] }

    private var startSelection: Binding<Date> {
        Binding(get: { draft.start }, set: { newStart in
            if setup?.allDay == true {
                let calendar = Calendar.autoupdatingCurrent
                let days = max(1, calendar.dateComponents([.day], from: draft.start, to: draft.end).day ?? 1)
                let dayStart = calendar.startOfDay(for: newStart)
                draft.start = dayStart
                draft.end = calendar.date(byAdding: .day, value: days, to: dayStart) ?? draft.end
            } else {
                let duration = draft.end.timeIntervalSince(draft.start)
                draft.start = newStart
                draft.end = newStart.addingTimeInterval(duration > 0 ? duration : 3600)
            }
        })
    }

    private var endSelection: Binding<Date> {
        guard setup?.allDay == true else { return $draft.end }
        let calendar = Calendar.autoupdatingCurrent
        return Binding(get: {
            calendar.date(byAdding: .day, value: -1, to: draft.end) ?? draft.end
        }, set: { lastDay in
            draft.end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastDay)) ?? draft.end
        })
    }

    private func load() async {
        guard setup == nil else { return }
        let result = await Task.detached(priority: .userInitiated) { ScheduleEditorSetup.load(target) }.value
        guard !Task.isCancelled else { return }
        if let result {
            draft = result.fields
            calendarID = result.calendarID
            setup = result
        }
        loading = false
    }

    private func save() {
        guard canSave, let setup else { return }
        let changes = draft
        let destination = calendarID
        let target = target
        perform(.saved) {
            try changes.commit(target: target, calendarID: destination, original: setup.fields)
        }
    }

    private func delete() {
        guard !updating, setup?.editable == true, case .existing(let reference) = target else { return }
        perform(.deleted) { try reference.delete() }
    }

    private func perform(_ change: ScheduleEditorChange, operation: @escaping @Sendable () throws -> Void) {
        focusedField = nil
        updating = true
        Task {
            do {
                try await Task.detached(priority: .userInitiated, operation: operation).value
                onChanged(change)
                dismiss()
            } catch {
                updating = false
                failedChange = change
                changeFailed = true
            }
        }
    }
}

private struct ScheduleEditorSetup: Sendable {
    struct CalendarChoice: Identifiable, Sendable {
        let id: String
        let name: String
    }

    let fields: ScheduleEventFields
    let calendars: [CalendarChoice]
    let calendarID: String
    var originalCalendarName: String?
    var allDay = false
    var editable: Bool

    nonisolated static func load(_ target: ScheduleEditorTarget) -> Self? {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        let store = EKEventStore()
        switch target {
        case .new:
            let calendars = store.calendars(for: .event).filter(\.allowsContentModifications)
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                .map { CalendarChoice(id: $0.calendarIdentifier, name: name(for: $0)) }
            let preferred = store.defaultCalendarForNewEvents?.calendarIdentifier
            let selected = calendars.first { $0.id == preferred } ?? calendars.first
            let start = Calendar.autoupdatingCurrent.dateInterval(of: .minute, for: .now)?.start ?? .now
            return Self(fields: ScheduleEventFields(start: start, end: start.addingTimeInterval(3600)),
                        calendars: calendars, calendarID: selected?.id ?? "", editable: true)
        case .existing(let reference):
            guard let event = reference.resolve(in: store), let end = event.endDate else { return nil }
            let details = ScheduleEventFields.splitNotes(event.notes ?? "")
            let fields = ScheduleEventFields(title: event.title ?? "", location: event.location ?? "",
                                             companion: details.companion, notes: details.notes,
                                             start: reference.start, end: end)
            return Self(fields: fields, calendars: [], calendarID: reference.calendarID,
                        originalCalendarName: name(for: event.calendar), allDay: event.isAllDay,
                        editable: event.calendar.allowsContentModifications)
        }
    }

    private nonisolated static func name(for calendar: EKCalendar) -> String {
        [calendar.title, calendar.source?.title ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct ScheduleEventFields: Sendable {
    var title = ""
    var location = ""
    var companion = ""
    var notes = ""
    var start = Date.now
    var end = Date.now.addingTimeInterval(3600)

    private nonisolated static let companionPrefix = "함께할 사람: "

    nonisolated static func splitNotes(_ description: String) -> (companion: String, notes: String) {
        let blocks = description.split(separator: "\n\n", maxSplits: 1, omittingEmptySubsequences: false)
        if let first = blocks.first,
           let prefix = [companionPrefix, "With: "].first(where: { first.hasPrefix($0) }),
           !first.contains("\n") {
            return (String(first.dropFirst(prefix.count)), blocks.count > 1 ? String(blocks[1]) : "")
        }
        return ("", description)
    }

    nonisolated func commit(target: ScheduleEditorTarget, calendarID: String, original: Self) throws {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw SaveError.calendarUnavailable }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, end > start else { throw SaveError.invalidInput }

        let store = EKEventStore()
        let event: EKEvent
        let creating: Bool
        switch target {
        case .new:
            guard let calendar = store.calendar(withIdentifier: calendarID), calendar.allowsContentModifications else {
                throw SaveError.calendarUnavailable
            }
            event = EKEvent(eventStore: store)
            event.calendar = calendar
            event.timeZone = .autoupdatingCurrent
            creating = true
        case .existing(let reference):
            guard let existing = reference.resolve(in: store), existing.calendar.allowsContentModifications else {
                throw SaveError.calendarUnavailable
            }
            event = existing
            creating = false
        }

        if creating || title != original.title { event.title = name }
        if creating || start != original.start { event.startDate = start }
        if creating || end != original.end { event.endDate = end }
        if creating || location != original.location {
            let place = location.trimmingCharacters(in: .whitespacesAndNewlines)
            event.location = place.isEmpty ? nil : place
        }
        if creating || companion != original.companion || notes != original.notes {
            let person = companion.trimmingCharacters(in: .whitespacesAndNewlines)
            let memo = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            let lines = [person.isEmpty ? "" : Self.companionPrefix + person, memo].filter { !$0.isEmpty }
            event.notes = lines.isEmpty ? nil : lines.joined(separator: "\n\n")
        }

        if event.hasChanges { try store.save(event, span: .thisEvent, commit: true) }
    }

    private enum SaveError: Error { case calendarUnavailable, invalidInput }
}
