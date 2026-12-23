import Foundation

public struct Recurrence: Codable, Hashable, Sendable {
    public enum Frequency: String, Codable, CaseIterable, Sendable {
        case daily, weekdays, weekly, biweekly, monthly, yearly

        public var label: String {
            switch self {
            case .daily: "매일"
            case .weekdays: "평일마다"
            case .weekly: "매주"
            case .biweekly: "2주마다"
            case .monthly: "매월"
            case .yearly: "매년"
            }
        }
    }

    public var frequency: Frequency
    /// 이 날까지 반복(그날 포함). nil이면 계속.
    public var until: Date?

    public init(frequency: Frequency, until: Date? = nil) {
        self.frequency = frequency
        self.until = until
    }
}

public struct Occurrence: Hashable, Sendable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
}

extension EventItem {
    /// 구간과 겹치는 회차를 시작 순서대로 돌려준다. 끝 시각은 구간에 포함하지 않는다.
    public func occurrences(in range: DateInterval, calendar: Calendar) -> [Occurrence] {
        // 종일 일정은 서머타임에도 날짜 수가 유지되도록 "일" 단위로 길이를 잰다.
        let days = isAllDay ? max(1, calendar.dateComponents([.day], from: startAt, to: endAt).day ?? 1) : 0
        func end(for start: Date) -> Date {
            isAllDay ? calendar.date(byAdding: .day, value: days, to: start) ?? start : start.addingTimeInterval(duration)
        }
        func overlaps(_ start: Date) -> Bool {
            let end = end(for: start)
            if start == end { return start >= range.start && start < range.end }
            return start < range.end && end > range.start
        }

        guard let recurrence else {
            return overlaps(startAt) ? [Occurrence(start: startAt, end: end(for: startAt))] : []
        }

        let skipped = Set(exceptions)
        let lastDay = recurrence.until.map { calendar.startOfDay(for: $0) }
        var result: [Occurrence] = []
        var step = Self.firstStep(recurrence.frequency, from: startAt, near: range.start.addingTimeInterval(-max(duration, 0)), calendar: calendar)
        while let start = Self.date(recurrence.frequency, step: step, from: startAt, calendar: calendar) {
            step += 1
            guard let start = start.value else { continue }
            if start >= range.end { break }
            if let lastDay, calendar.startOfDay(for: start) > lastDay { break }
            if !skipped.contains(start), overlaps(start) {
                result.append(Occurrence(start: start, end: end(for: start)))
            }
        }
        return result
    }

    private struct Candidate { var value: Date? }

    /// step번째 후보. 31일이 없는 달처럼 회차가 없는 경우 value가 nil이다.
    private static func date(_ frequency: Recurrence.Frequency, step: Int, from start: Date, calendar: Calendar) -> Candidate? {
        func adding(_ component: Calendar.Component, _ value: Int) -> Date? {
            calendar.date(byAdding: component, value: value, to: start)
        }
        switch frequency {
        case .daily:
            return adding(.day, step).map { Candidate(value: $0) }
        case .weekdays:
            guard let date = adding(.day, step) else { return nil }
            let isWeekend = calendar.isDateInWeekend(date)
            return Candidate(value: isWeekend ? nil : date)
        case .weekly:
            return adding(.day, step * 7).map { Candidate(value: $0) }
        case .biweekly:
            return adding(.day, step * 14).map { Candidate(value: $0) }
        case .monthly, .yearly:
            guard let date = adding(frequency == .monthly ? .month : .year, step) else { return nil }
            // Calendar는 1/31 + 1개월을 2/28로 당긴다. 그런 달은 건너뛴다.
            let sameDay = calendar.component(.day, from: date) == calendar.component(.day, from: start)
            return Candidate(value: sameDay ? date : nil)
        }
    }

    /// 오래된 반복 일정도 처음부터 세지 않도록 구간 바로 앞 회차로 건너뛴다.
    private static func firstStep(_ frequency: Recurrence.Frequency, from start: Date, near target: Date, calendar: Calendar) -> Int {
        guard target > start else { return 0 }
        let span: Int? =
            switch frequency {
            case .daily, .weekdays: calendar.dateComponents([.day], from: start, to: target).day
            case .weekly: calendar.dateComponents([.day], from: start, to: target).day.map { $0 / 7 }
            case .biweekly: calendar.dateComponents([.day], from: start, to: target).day.map { $0 / 14 }
            case .monthly: calendar.dateComponents([.month], from: start, to: target).month
            case .yearly: calendar.dateComponents([.year], from: start, to: target).year
            }
        return max(0, (span ?? 0) - 1)
    }
}
