import Foundation

/// 캘린더 화면의 자리 배치 계산.
public enum CalendarLayout {
    public struct Slot: Equatable, Sendable {
        /// 왼쪽부터 몇 번째 칸인지.
        public var column: Int
        /// 이 묶음이 나눠 쓰는 칸 수.
        public var columns: Int
        /// 오른쪽이 비어 있어 넓게 쓸 수 있는 칸 수.
        public var span: Int
    }

    /// 겹치는 일정끼리 칸을 나눈다. 결과는 입력과 같은 순서다.
    /// minimumLength보다 짧은 일정은 그만큼 자리를 차지하는 것으로 본다(화면에서 최소 높이로 그리기 때문).
    public static func slots(for intervals: [DateInterval], minimumLength: TimeInterval = 0) -> [Slot] {
        let padded = intervals.map { DateInterval(start: $0.start, duration: max($0.duration, minimumLength, 1)) }
        let order = padded.indices.sorted {
            (padded[$0].start, -padded[$0].duration, $0) < (padded[$1].start, -padded[$1].duration, $1)
        }
        var result = [Slot](repeating: Slot(column: 0, columns: 1, span: 1), count: intervals.count)
        var cluster: [Int] = []
        var clusterEnd = Date.distantPast
        var columnEnds: [Date] = []

        func close() {
            for index in cluster {
                result[index].columns = columnEnds.count
                var span = 1
                for column in (result[index].column + 1)..<max(columnEnds.count, result[index].column + 1) {
                    let isBlocked = cluster.contains { result[$0].column == column && overlaps(padded[$0], padded[index]) }
                    if isBlocked { break }
                    span += 1
                }
                result[index].span = span
            }
            cluster = []
            columnEnds = []
        }

        for index in order {
            let interval = padded[index]
            if interval.start >= clusterEnd { close() }
            let column = columnEnds.firstIndex { $0 <= interval.start } ?? columnEnds.count
            if column == columnEnds.count { columnEnds.append(interval.end) } else { columnEnds[column] = interval.end }
            result[index].column = column
            cluster.append(index)
            clusterEnd = max(clusterEnd, interval.end)
        }
        close()
        return result
    }

    private static func overlaps(_ a: DateInterval, _ b: DateInterval) -> Bool { a.start < b.end && b.start < a.end }

    public struct Bar: Equatable, Sendable {
        public var index: Int
        public var row: Int
        public var firstDay: Int
        public var lastDay: Int
        public var continuesBefore: Bool
        public var continuesAfter: Bool
    }

    /// 여러 날에 걸친 일정을 한 주(또는 여러 날) 안에서 줄 번호로 배치한다.
    /// days는 연속된 날의 0시 목록, intervals의 끝은 포함하지 않는다.
    public static func bars(for intervals: [DateInterval], days: [Date], calendar: Calendar) -> [Bar] {
        guard let first = days.first, let last = days.last, let end = calendar.date(byAdding: .day, value: 1, to: last) else { return [] }
        let candidates: [(index: Int, first: Int, last: Int, before: Bool, after: Bool)] = intervals.enumerated().compactMap { index, interval in
            let isInstant = interval.duration == 0
            guard interval.start < end, interval.end > first || (isInstant && interval.start >= first) else { return nil }
            let from = days.lastIndex { $0 <= interval.start } ?? 0
            // 자정에 끝나는 일정은 그 전날까지로 본다.
            let to = isInstant ? from : (days.lastIndex { $0 < interval.end } ?? from)
            return (index, from, max(from, to), interval.start < first, interval.end > end)
        }
        let ordered = candidates.sorted {
            ($0.first, $0.first - $0.last, intervals[$0.index].start, $0.index) < ($1.first, $1.first - $1.last, intervals[$1.index].start, $1.index)
        }
        var rowEnds: [Int] = []
        return ordered.map { item in
            let row = rowEnds.firstIndex { $0 < item.first } ?? rowEnds.count
            if row == rowEnds.count { rowEnds.append(item.last) } else { rowEnds[row] = item.last }
            return Bar(index: item.index, row: row, firstDay: item.first, lastDay: item.last, continuesBefore: item.before, continuesAfter: item.after)
        }
    }

    /// 한 달을 채우는 주 단위 날짜. 항상 꽉 찬 주이며 필요한 만큼(4~6주)만 돌려준다.
    public static func monthGrid(containing date: Date, calendar: Calendar) -> [[Date]] {
        guard let month = calendar.dateInterval(of: .month, for: date) else { return [] }
        var day = weekStart(of: month.start, calendar: calendar)
        var weeks: [[Date]] = []
        while day < month.end {
            let week = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: day) }
            weeks.append(week)
            guard let next = calendar.date(byAdding: .day, value: 7, to: day) else { break }
            day = next
        }
        return weeks
    }

    public static func weekStart(of date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let offset = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: -offset, to: day) ?? day
    }

    /// 분 단위로 가장 가까운 눈금에 맞춘다.
    public static func snap(minutes: Double, to step: Int) -> Int { Int((minutes / Double(step)).rounded()) * step }
}
