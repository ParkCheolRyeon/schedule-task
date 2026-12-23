import Foundation
import GadakCore

/// 지금을 기준으로 날짜를 짧은 한국어로 적는다.
struct KoreanClock {
    var now: Date
    var calendar: Calendar

    private static let weekdays = ["일", "월", "화", "수", "목", "금", "토"]

    func weekday(_ date: Date) -> String { Self.weekdays[calendar.component(.weekday, from: date) - 1] }

    /// 오늘을 0으로 센 날짜 차이.
    func days(to date: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    func time(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// 12월 23일 수요일
    func fullDay(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year == calendar.component(.year, from: now) ? "" : "\(parts.year ?? 0)년 "
        return "\(year)\(parts.month ?? 0)월 \(parts.day ?? 0)일 \(weekday(date))요일"
    }

    /// 2026년 12월
    func month(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return "\(parts.year ?? 0)년 \(parts.month ?? 0)월"
    }

    /// 12/28 월
    func shortDay(_ date: Date) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)/\(parts.day ?? 0) \(weekday(date))"
    }

    /// 어제, 오늘, 내일, 모레, 아니면 12/28 월
    func day(_ date: Date) -> String {
        switch days(to: date) {
        case -1: "어제"
        case 0: "오늘"
        case 1: "내일"
        case 2: "모레"
        default: shortDay(date)
        }
    }

    func moment(_ date: Date) -> String { "\(day(date)) \(time(date))" }

    func due(_ task: TaskItem) -> String? {
        guard let due = task.dueAt else { return nil }
        let gap = days(to: due)
        if !task.isDone, gap < 0 { return "\(-gap)일 지남" }
        return task.dueHasTime ? moment(due) : day(due)
    }

    /// 방금, 12분 전, 3시간 전, 어제, 5일 전, 12/3 목
    func ago(_ date: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        let gap = -days(to: date)
        if seconds < 60 { return "방금" }
        if seconds < 3600 { return "\(Int(seconds / 60))분 전" }
        if gap == 0 { return "\(Int(seconds / 3600))시간 전" }
        if gap == 1 { return "어제" }
        return gap <= 13 ? "\(gap)일 전" : shortDay(date)
    }

    func range(_ start: Date, _ end: Date, isAllDay: Bool) -> String {
        if isAllDay {
            let last = calendar.date(byAdding: .second, value: -1, to: end) ?? end
            return calendar.isDate(start, inSameDayAs: last) || end <= start ? "\(day(start)) 종일" : "\(day(start)) ~ \(day(last))"
        }
        if start == end { return moment(start) }
        return calendar.isDate(start, inSameDayAs: end) ? "\(moment(start)) ~ \(time(end))" : "\(moment(start)) ~ \(moment(end))"
    }

    func duration(_ minutes: Int) -> String {
        let (hours, rest) = (minutes / 60, minutes % 60)
        if hours == 0 { return "\(rest)분" }
        return rest == 0 ? "\(hours)시간" : "\(hours)시간 \(rest)분"
    }

    func lead(_ minutes: Int) -> String {
        if minutes == 0 { return "정각" }
        if minutes % 1440 == 0 { return "\(minutes / 1440)일 전" }
        return minutes % 60 == 0 ? "\(minutes / 60)시간 전" : "\(minutes)분 전"
    }
}
