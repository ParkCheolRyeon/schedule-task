import Foundation

public struct PlannedNotification: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable { case event, task, followUp, briefing }

    public var id: String
    public var kind: Kind
    public var fireAt: Date
    public var title: String
    public var body: String
    /// 알림을 누르면 열 항목(할 일, 스레드, 일정 ID).
    public var targetID: String?
}

/// 시스템 캘린더에서 읽은 일정 중 알림 계획에 필요한 부분만.
public struct ExternalEvent: Equatable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var isAllDay: Bool
    /// 시스템 캘린더 앱이 이미 알려 주는 일정이면 가닥은 알리지 않는다.
    public var hasOwnAlarm: Bool
    public var location: String

    public init(id: String, title: String, start: Date, isAllDay: Bool, hasOwnAlarm: Bool, location: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.isAllDay = isAllDay
        self.hasOwnAlarm = hasOwnAlarm
        self.location = location
    }
}

public struct NotificationRules: Equatable, Sendable {
    /// 하루를 시작하며 받는 요약의 시각(자정부터 분).
    public var briefingMinute: Int
    public var isBriefingOn: Bool
    public var skipsWeekendBriefing: Bool
    /// 알림을 따로 정하지 않은 일정과 할 일에 쓰는 기본값(분 전). nil이면 알리지 않는다.
    public var defaultEventLead: Int?
    public var defaultTaskLead: Int?
    public var notifiesFollowUps: Bool

    public init(
        briefingMinute: Int, isBriefingOn: Bool, skipsWeekendBriefing: Bool, defaultEventLead: Int?, defaultTaskLead: Int?,
        notifiesFollowUps: Bool
    ) {
        self.briefingMinute = briefingMinute
        self.isBriefingOn = isBriefingOn
        self.skipsWeekendBriefing = skipsWeekendBriefing
        self.defaultEventLead = defaultEventLead
        self.defaultTaskLead = defaultTaskLead
        self.notifiesFollowUps = notifiesFollowUps
    }
}

/// 앞으로 보낼 알림을 한 번에 계산한다. 데이터가 바뀔 때마다 다시 계산해 통째로 갈아 끼운다.
public struct NotificationPlanner {
    public var calendar: Calendar
    public var rules: NotificationRules
    /// 며칠 앞까지 예약할지.
    public var horizonDays = 14
    /// macOS가 예약 알림을 무한정 받아 주지 않으므로 가까운 것부터 이만큼만 예약한다.
    public var limit = 60

    public init(calendar: Calendar, rules: NotificationRules) {
        self.calendar = calendar
        self.rules = rules
    }

    public func plan(_ data: Dataset, external: [ExternalEvent] = [], now: Date) -> [PlannedNotification] {
        guard let horizon = calendar.date(byAdding: .day, value: horizonDays, to: now) else { return [] }
        let window = DateInterval(start: now, end: horizon)
        var result: [PlannedNotification] = []
        func add(_ notification: PlannedNotification) {
            if notification.fireAt > now, notification.fireAt <= horizon { result.append(notification) }
        }

        for event in data.events {
            let leads = event.remindBefore.isEmpty && !event.isAllDay ? rules.defaultEventLead.map { [$0] } ?? [] : event.remindBefore
            guard let longest = leads.max() else { continue }
            let range = DateInterval(start: now, end: horizon.addingTimeInterval(Double(longest) * 60))
            for occurrence in event.occurrences(in: range, calendar: calendar) {
                for lead in Set(leads) {
                    add(
                        .init(
                            id: "event-\(event.id)-\(Int(occurrence.start.timeIntervalSince1970))-\(lead)", kind: .event,
                            fireAt: fireDate(for: occurrence.start, lead: lead, isAllDay: event.isAllDay),
                            title: event.title,
                            body: startText(occurrence.start, lead: lead, isAllDay: event.isAllDay, place: event.location),
                            targetID: event.id))
                }
            }
        }

        if let lead = rules.defaultEventLead {
            for event in external where !event.isAllDay && !event.hasOwnAlarm && window.contains(event.start) {
                add(
                    .init(
                        id: "external-\(event.id)-\(Int(event.start.timeIntervalSince1970))", kind: .event,
                        fireAt: event.start.addingTimeInterval(Double(-lead) * 60), title: event.title,
                        body: startText(event.start, lead: lead, isAllDay: false, place: event.location), targetID: nil))
            }
        }

        for task in data.tasks where !task.isDone && task.isMine {
            if let due = task.dueAt {
                if task.dueHasTime {
                    let leads = task.remindBefore.isEmpty ? rules.defaultTaskLead.map { [$0] } ?? [] : task.remindBefore
                    for lead in Set(leads) {
                        add(
                            .init(
                                id: "task-\(task.id)-\(lead)", kind: .task, fireAt: due.addingTimeInterval(Double(-lead) * 60),
                                title: task.title,
                                body: lead == 0 ? "지금 마감입니다." : "\(clock(due)) 마감, \(leadText(lead)) 남았습니다.", targetID: task.id))
                    }
                } else if task.isImportant || task.priority == .high {
                    // 시간이 없는 마감은 아침 요약에 들어가고, 중요한 것만 따로 알린다.
                    add(.init(id: "task-\(task.id)-day", kind: .task, fireAt: briefing(on: due), title: task.title, body: "오늘까지입니다.", targetID: task.id))
                }
            }
            if let start = task.plannedStartAt {
                add(.init(id: "task-\(task.id)-plan", kind: .task, fireAt: start, title: task.title, body: "시작하기로 한 시간입니다.", targetID: task.id))
            }
        }

        if rules.notifiesFollowUps {
            for thread in data.threads where thread.state != .done {
                guard let day = thread.followUpOn else { continue }
                let body = thread.nextAction ?? (thread.waitingOn.map { "\($0) 님의 답을 다시 확인해 주세요." } ?? "다시 확인하기로 한 날입니다.")
                add(.init(id: "thread-\(thread.id)-follow", kind: .followUp, fireAt: briefing(on: day), title: thread.title, body: body, targetID: thread.id))
            }
        }

        if rules.isBriefingOn {
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { continue }
                if rules.skipsWeekendBriefing, calendar.isDateInWeekend(day) { continue }
                guard let body = briefingText(data, external: external, on: day) else { continue }
                add(.init(id: "briefing-\(Int(day.timeIntervalSince1970))", kind: .briefing, fireAt: briefing(on: day), title: "오늘의 가닥", body: body, targetID: nil))
            }
        }

        return Array(result.sorted { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }.prefix(limit))
    }

    /// 그날 챙길 것이 없으면 nil.
    func briefingText(_ data: Dataset, external: [ExternalEvent], on day: Date) -> String? {
        guard let end = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        let range = DateInterval(start: day, end: end)
        let events =
            data.events.reduce(0) { $0 + $1.occurrences(in: range, calendar: calendar).count }
            + external.count { $0.start >= day && $0.start < end }
        let mine = data.tasks.filter { $0.isMine && !$0.isDone }
        let due = mine.count { $0.dueAt.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
        let late = mine.count { $0.dueAt.map { calendar.startOfDay(for: $0) < day } ?? false }
        let turns = data.threads.count { $0.state == .myTurn }
        var parts: [String] = []
        if events > 0 { parts.append("일정 \(events)개") }
        if due > 0 { parts.append("오늘 마감 \(due)건") }
        if late > 0 { parts.append("지난 마감 \(late)건") }
        if turns > 0 { parts.append("내 차례 스레드 \(turns)개") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func briefing(on day: Date) -> Date {
        calendar.date(bySettingHour: rules.briefingMinute / 60, minute: rules.briefingMinute % 60, second: 0, of: day) ?? day
    }

    /// 종일 일정은 자정이 아니라 아침 요약 시각을 기준으로 앞당긴다.
    private func fireDate(for start: Date, lead: Int, isAllDay: Bool) -> Date {
        (isAllDay ? briefing(on: start) : start).addingTimeInterval(Double(-lead) * 60)
    }

    private func startText(_ start: Date, lead: Int, isAllDay: Bool, place: String) -> String {
        let suffix = place.isEmpty ? "" : ", \(place)"
        if isAllDay { return "종일 일정입니다\(suffix)" }
        return lead == 0 ? "지금 시작합니다\(suffix)" : "\(clock(start))에 시작합니다\(suffix)"
    }

    private func clock(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private func leadText(_ minutes: Int) -> String {
        if minutes % 1440 == 0 { return "\(minutes / 1440)일" }
        if minutes % 60 == 0 { return "\(minutes / 60)시간" }
        return "\(minutes)분"
    }
}
