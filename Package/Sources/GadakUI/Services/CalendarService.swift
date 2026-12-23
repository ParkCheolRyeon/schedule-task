import AppKit
import EventKit
import GadakCore
import Observation

struct SystemCalendar: Identifiable, Hashable {
    var id: String
    var title: String
    /// 계정 이름(iCloud, Google 등)
    var account: String
    var color: NSColor
    var isWritable: Bool
}

struct SystemEvent: Identifiable, Hashable {
    /// 반복 일정은 회차마다 식별자가 같아서 시작 시각까지 붙여 구분한다.
    var id: String { "\(eventID)|\(start.timeIntervalSince1970)" }
    var eventID: String
    var calendarID: String
    var title: String
    var start: Date
    /// 끝 시각 미포함. 종일 일정은 다음 날 0시.
    var end: Date
    var isAllDay: Bool
    var color: NSColor
    var location: String
    var notes: String
    var isWritable: Bool
    var isRecurring: Bool
    var hasAlarm: Bool
}

/// 맥 캘린더(EventKit). 시스템 설정에 Google 계정을 추가해 두면 Google 캘린더도 여기로 들어온다.
@Observable
final class CalendarService {
    enum Access { case notAsked, granted, denied }

    private(set) var access: Access
    private(set) var calendars: [SystemCalendar] = []
    /// 캘린더 내용이 바뀔 때마다 올라간다. 화면은 이 값을 읽어 다시 그린다.
    private(set) var revision = 0

    @ObservationIgnored private let store: EKEventStore?
    @ObservationIgnored private var cache: [DateInterval: [SystemEvent]] = [:]
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private let samples: [SystemEvent]

    init() {
        let store = EKEventStore()
        self.store = store
        samples = []
        access = Self.currentAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    /// 화면 확인과 테스트용. 시스템 캘린더를 건드리지 않는다.
    init(samples: [SystemEvent], calendars: [SystemCalendar], access: Access = .granted) {
        store = nil
        self.samples = samples
        self.calendars = calendars
        self.access = access
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func requestAccess() async {
        guard let store else { return }
        _ = try? await store.requestFullAccessToEvents()
        refreshAccess()
    }

    /// 시스템 설정에서 권한을 바꾸고 돌아왔을 때도 부른다.
    func refreshAccess() {
        guard store != nil else { return }
        let latest = Self.currentAccess()
        if latest != access {
            access = latest
            reload()
        }
    }

    private func reload() {
        cache = [:]
        if let store, access == .granted {
            calendars = store.calendars(for: .event)
                .map { SystemCalendar(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "", color: $0.color, isWritable: $0.allowsContentModifications) }
                .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        }
        revision += 1
    }

    func events(in range: DateInterval) -> [SystemEvent] {
        _ = revision
        guard let store else { return samples.filter { $0.start < range.end && $0.end > range.start } }
        guard access == .granted else { return [] }
        if let cached = cache[range] { return cached }
        let events = store.events(matching: store.predicateForEvents(withStart: range.start, end: range.end, calendars: nil)).map(Self.convert)
        cache[range] = events
        return events
    }

    private static func convert(_ event: EKEvent) -> SystemEvent {
        let calendar = Calendar.current
        var (start, end) = (event.startDate ?? .now, event.endDate ?? .now)
        if event.isAllDay {
            // EventKit은 종일 일정의 끝을 마지막 날 23:59:59로 준다.
            start = calendar.startOfDay(for: start)
            let lastDay = calendar.startOfDay(for: max(start, end.addingTimeInterval(-1)))
            end = calendar.date(byAdding: .day, value: 1, to: lastDay) ?? end
        }
        return SystemEvent(
            eventID: event.eventIdentifier ?? event.calendarItemIdentifier, calendarID: event.calendar?.calendarIdentifier ?? "", title: event.title ?? "제목 없음",
            start: start, end: max(start, end), isAllDay: event.isAllDay, color: event.calendar?.color ?? .systemGray, location: event.location ?? "",
            notes: event.notes ?? "", isWritable: event.calendar?.allowsContentModifications ?? false, isRecurring: event.hasRecurrenceRules,
            hasAlarm: event.hasAlarms)
    }

    // MARK: 쓰기

    enum Failure: LocalizedError {
        case gone, readOnly

        var errorDescription: String? {
            switch self {
            case .gone: "캘린더에서 이 일정을 찾을 수 없습니다. 다른 기기에서 지워졌을 수 있습니다."
            case .readOnly: "이 캘린더는 읽기 전용입니다."
            }
        }
    }

    struct Draft {
        var title: String
        var start: Date
        var end: Date
        var isAllDay: Bool
        var location: String
        var notes: String
        var recurrence: Recurrence?
        var remindBefore: [Int]
    }

    func create(_ draft: Draft, in calendarID: String) throws {
        guard let store else { return }
        guard let calendar = store.calendar(withIdentifier: calendarID) else { throw Failure.gone }
        guard calendar.allowsContentModifications else { throw Failure.readOnly }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        fill(event, with: draft)
        if let recurrence = draft.recurrence { event.recurrenceRules = [Self.rule(recurrence)] }
        event.alarms = draft.remindBefore.map { EKAlarm(relativeOffset: Double(-$0) * 60) }
        try store.save(event, span: .futureEvents, commit: true)
        reload()
    }

    func update(_ original: SystemEvent, with draft: Draft, allFuture: Bool) throws {
        guard let store else { return }
        let event = try find(original)
        fill(event, with: draft)
        event.alarms = draft.remindBefore.map { EKAlarm(relativeOffset: Double(-$0) * 60) }
        try store.save(event, span: allFuture ? .futureEvents : .thisEvent, commit: true)
        reload()
    }

    func move(_ original: SystemEvent, to start: Date, end: Date) throws {
        guard let store else { return }
        let event = try find(original)
        event.startDate = start
        event.endDate = original.isAllDay ? end.addingTimeInterval(-1) : end
        try store.save(event, span: .thisEvent, commit: true)
        reload()
    }

    func delete(_ original: SystemEvent, allFuture: Bool) throws {
        guard let store else { return }
        try store.remove(find(original), span: allFuture ? .futureEvents : .thisEvent, commit: true)
        reload()
    }

    func reminders(of event: SystemEvent) -> [Int] {
        guard let found = try? find(event) else { return [] }
        return (found.alarms ?? []).filter { $0.absoluteDate == nil && $0.relativeOffset <= 0 }.map { Int(-$0.relativeOffset / 60) }
    }

    private func fill(_ event: EKEvent, with draft: Draft) {
        event.title = draft.title
        event.isAllDay = draft.isAllDay
        event.startDate = draft.start
        event.endDate = draft.isAllDay ? draft.end.addingTimeInterval(-1) : draft.end
        event.location = draft.location.isEmpty ? nil : draft.location
        event.notes = draft.notes.isEmpty ? nil : draft.notes
    }

    /// eventIdentifier만으로는 반복 일정의 첫 회차가 나오므로 시작 시각까지 맞는 회차를 찾는다.
    private func find(_ original: SystemEvent) throws -> EKEvent {
        guard let store else { throw Failure.gone }
        let predicate = store.predicateForEvents(withStart: original.start.addingTimeInterval(-1), end: original.end.addingTimeInterval(1), calendars: nil)
        let match = store.events(matching: predicate).first {
            ($0.eventIdentifier == original.eventID || $0.calendarItemIdentifier == original.eventID) && Self.convert($0).start == original.start
        }
        guard let event = match ?? (original.isRecurring ? nil : store.event(withIdentifier: original.eventID)) else { throw Failure.gone }
        guard event.calendar?.allowsContentModifications == true else { throw Failure.readOnly }
        return event
    }

    private static func rule(_ recurrence: Recurrence) -> EKRecurrenceRule {
        let end = recurrence.until.map { EKRecurrenceEnd(end: Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: $0) ?? $0) }
        func simple(_ frequency: EKRecurrenceFrequency, _ interval: Int = 1) -> EKRecurrenceRule {
            EKRecurrenceRule(recurrenceWith: frequency, interval: interval, end: end)
        }
        switch recurrence.frequency {
        case .daily: return simple(.daily)
        case .weekdays:
            let days = [EKWeekday.monday, .tuesday, .wednesday, .thursday, .friday].map { EKRecurrenceDayOfWeek($0) }
            return EKRecurrenceRule(
                recurrenceWith: .weekly, interval: 1, daysOfTheWeek: days, daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil,
                daysOfTheYear: nil, setPositions: nil, end: end)
        case .weekly: return simple(.weekly)
        case .biweekly: return simple(.weekly, 2)
        case .monthly: return simple(.monthly)
        case .yearly: return simple(.yearly)
        }
    }

    static func openInternetAccounts() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!)
    }

    static func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }
}
