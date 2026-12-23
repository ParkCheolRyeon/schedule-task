import Foundation

/// 한국어 문장에서 날짜, 시간, 길이 표현을 찾아낸다.
public struct DatePhrase {
    public var calendar: Calendar
    public var now: Date

    public init(calendar: Calendar = .current, now: Date = .now) {
        self.calendar = calendar
        self.now = now
    }

    public struct Day: Equatable {
        public var date: Date
        public var range: Range<String.Index>
    }

    public struct Time: Equatable {
        public var hour: Int
        public var minute: Int
        public var range: Range<String.Index>
    }

    private var today: Date { calendar.startOfDay(for: now) }

    private func adding(days: Int, to date: Date? = nil) -> Date {
        calendar.date(byAdding: .day, value: days, to: date ?? today) ?? today
    }

    /// 월요일을 0으로 센 요일.
    private func weekdayIndex(of date: Date) -> Int { (calendar.component(.weekday, from: date) + 5) % 7 }

    static let weekdays: [Character: Int] = ["월": 0, "화": 1, "수": 2, "목": 3, "금": 4, "토": 5, "일": 6]

    public func nextWeekday(_ index: Int) -> Date {
        adding(days: (index - weekdayIndex(of: today) + 7) % 7)
    }

    /// 연도가 없는 날짜는 오늘과 가장 가까운 해로 본다. 12월에 쓴 "1/29"는 내년이다.
    public func date(month: Int, day: Int, year: Int? = nil) -> Date? {
        func make(_ year: Int) -> Date? {
            guard (1...12).contains(month), (1...31).contains(day) else { return nil }
            let components = DateComponents(year: year, month: month, day: day)
            guard let date = calendar.date(from: components), calendar.component(.day, from: date) == day else { return nil }
            return calendar.startOfDay(for: date)
        }
        if let year { return make(year) }
        let current = calendar.component(.year, from: now)
        return [current - 1, current, current + 1].compactMap(make)
            .min { abs($0.timeIntervalSince(today)) < abs($1.timeIntervalSince(today)) }
    }

    /// 문장에서 처음 나오는 날짜.
    public func firstDay(in text: String) -> Day? { days(in: text).first }

    /// 문장에 나오는 날짜를 나온 순서대로. 서로 겹치는 표현은 먼저 찾은 구체적인 쪽만 남긴다.
    public func days(in text: String) -> [Day] {
        var found: [Day] = []
        func add(_ range: Range<String.Index>, _ date: Date?) {
            guard let date, !found.contains(where: { $0.range.overlaps(range) }) else { return }
            found.append(Day(date: date, range: range))
        }

        for match in text.matches(of: /(20\d{2})\s?[-.\/년]\s?(\d{1,2})\s?[-.\/월]\s?(\d{1,2})일?(?:\s?\([월화수목금토일]\))?/) {
            add(match.range, date(month: Int(match.2)!, day: Int(match.3)!, year: Int(match.1)!))
        }
        for match in text.matches(of: /(\d{1,2})월\s?(\d{1,2})일(?:\s?\([월화수목금토일]\))?/) {
            add(match.range, date(month: Int(match.1)!, day: Int(match.2)!))
        }
        for match in text.matches(of: /(\d{1,2})\/(\d{1,2})(?:\s?\([월화수목금토일]\)|일(?!차|간))?/) {
            guard !isInsideNumber(match.range, in: text) else { continue }
            add(match.range, date(month: Int(match.1)!, day: Int(match.2)!))
        }
        for match in text.matches(of: /(이번|다다음|다음)\s?주\s?([월화수목금토일])(?:요일)?/) {
            let weeks = switch match.1 { case "이번": 0; case "다음": 1; default: 2 }
            let monday = adding(days: -weekdayIndex(of: today) + weeks * 7)
            add(match.range, adding(days: Self.weekdays[match.2.first!]!, to: monday))
        }
        for match in text.matches(of: /(차주|금주)\s?([월화수목금토일])(?:요일)?/) {
            let monday = adding(days: -weekdayIndex(of: today) + (match.1 == "차주" ? 7 : 0))
            add(match.range, adding(days: Self.weekdays[match.2.first!]!, to: monday))
        }
        for match in text.matches(of: /(이번|다음)\s?주말/) {
            let saturday = adding(days: 5 - weekdayIndex(of: today))
            add(match.range, match.1 == "이번" ? max(saturday, today) : adding(days: 7, to: saturday))
        }
        for match in text.matches(of: /([월화수목금토일])요일/) {
            add(match.range, nextWeekday(Self.weekdays[match.1.first!]!))
        }
        for match in text.matches(of: /(\d{1,3})(일|주)\s?(?:뒤|후)/) {
            add(match.range, adding(days: Int(match.1)! * (match.2 == "주" ? 7 : 1)))
        }
        for match in text.matches(of: /오늘|금일|내일|명일|모레|글피/) {
            let days = switch match.0 { case "오늘", "금일": 0; case "내일", "명일": 1; case "모레": 2; default: 3 }
            add(match.range, adding(days: days))
        }
        for match in text.matches(of: /월말/) {
            let nextMonth = calendar.dateInterval(of: .month, for: now)?.end
            add(match.range, nextMonth.map { adding(days: -1, to: $0) })
        }
        for match in text.matches(of: /(\d{1,2})일(?!차|간|정|째|\s?(?:뒤|후|전|동안))/) {
            guard !isInsideNumber(match.range, in: text) else { continue }
            add(match.range, nextDay(ofMonth: Int(match.1)!))
        }
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// "25일"은 오늘 이후 처음 오는 25일.
    private func nextDay(ofMonth day: Int) -> Date? {
        let parts = calendar.dateComponents([.year, .month], from: now)
        guard let year = parts.year, let month = parts.month else { return nil }
        for offset in 0...2 {
            let index = month - 1 + offset
            if let date = date(month: index % 12 + 1, day: day, year: year + index / 12), date >= today { return date }
        }
        return nil
    }

    /// 버전 번호나 주소 한가운데를 날짜로 착각하지 않게 앞뒤 글자를 본다.
    private func isInsideNumber(_ range: Range<String.Index>, in text: String) -> Bool {
        if range.lowerBound > text.startIndex {
            let before = text[text.index(before: range.lowerBound)]
            if before.isNumber || before == "/" || before == "." || before == "v" { return true }
        }
        if range.upperBound < text.endIndex {
            let after = text[range.upperBound]
            if after.isNumber || after == "/" { return true }
        }
        return false
    }

    /// 문장에 나오는 시각을 나온 순서대로.
    public func times(in text: String) -> [Time] {
        var found: [Time] = []
        func add(_ range: Range<String.Index>, _ marker: Substring?, _ hour: Int, _ minute: Int) {
            guard !found.contains(where: { $0.range.overlaps(range) }), let hour = Self.hour24(hour, marker: marker), (0..<60).contains(minute) else { return }
            found.append(Time(hour: hour, minute: minute, range: range))
        }
        for match in text.matches(of: /(?:(오전|오후|아침|낮|저녁|밤|새벽)\s?)?(\d{1,2}):(\d{2})/) {
            add(match.range, match.1 ?? "", Int(match.2)!, Int(match.3)!)
        }
        for match in text.matches(of: /(?:(오전|오후|아침|낮|저녁|밤|새벽)\s?)?(\d{1,2})시(?!간)(?:\s?(\d{1,2})분|\s?(반)(?![가-힣]))?/) {
            add(match.range, match.1, Int(match.2)!, match.3.map { Int($0)! } ?? (match.4 == nil ? 0 : 30))
        }
        for match in text.matches(of: /정오|자정/) {
            add(match.range, "", match.0 == "정오" ? 12 : 0, 0)
        }
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// marker가 nil이면(그냥 "3시") 업무 시간 쪽으로 해석한다: 1~6시는 오후, 7~12시는 그대로.
    static func hour24(_ hour: Int, marker: Substring?) -> Int? {
        guard (0...24).contains(hour) else { return nil }
        let hour = hour == 24 ? 0 : hour
        switch marker {
        case nil: return (1...6).contains(hour) ? hour + 12 : hour
        case "오전", "아침", "새벽": return hour == 12 ? 0 : hour
        case "오후", "낮", "저녁", "밤":
            if hour == 12 { return marker == "밤" ? 0 : 12 }
            return hour < 12 ? hour + 12 : hour
        default: return hour
        }
    }

    public func at(_ time: Time, on day: Date) -> Date {
        calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) ?? day
    }
}
