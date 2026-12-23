import Foundation

/// 한 줄 입력을 해석한 결과. "내일 오후 3시 주간회의 1시간 #축제" 같은 문장을 받는다.
public struct QuickEntry: Equatable, Sendable {
    public enum Kind: Sendable { case task, event }

    public var kind: Kind
    public var title: String
    public var day: Date?
    /// 시각이 있으면 그 시각, 없으면 nil.
    public var startAt: Date?
    public var endAt: Date?
    public var recurrence: Recurrence?
    public var remindBefore: [Int] = []
    public var priority: Priority = .none
    public var isImportant = false
    public var codes: [String] = []
    public var projectID: RecordID?
    public var ownerName: String?

    public var dueAt: Date? { startAt ?? day }
}

public struct QuickParser {
    public var phrase: DatePhrase
    public var projects: [Project]
    /// 길이를 적지 않은 일정의 기본 길이(분).
    public var defaultEventMinutes: Int

    public init(calendar: Calendar = .current, now: Date = .now, projects: [Project], defaultEventMinutes: Int) {
        phrase = DatePhrase(calendar: calendar, now: now)
        self.projects = projects
        self.defaultEventMinutes = defaultEventMinutes
    }

    private static let eventWords = [
        "회의", "미팅", "면담", "인터뷰", "워크숍", "워크샵", "컨퍼런스", "세미나", "발표", "점심", "약속", "외근", "휴가", "반차", "연차", "교육",
        "행사", "회식",
    ]

    public func parse(_ input: String) -> QuickEntry {
        var text = input
        var entry = QuickEntry(kind: .task, title: "")
        let calendar = phrase.calendar

        // 앞에서 해석한 부분은 지워 가며 다음 표현을 찾는다.
        func take(_ range: Range<String.Index>) { text.replaceSubrange(range, with: " ") }

        if let match = text.firstMatch(of: /#([^\s#]+)/), let project = project(named: String(match.1)) {
            entry.projectID = project.id
            take(match.range)
        }
        if let match = text.firstMatch(of: /@([^\s@]+)/) {
            entry.ownerName = String(match.1)
            take(match.range)
        }
        if let match = text.firstMatch(of: /(?:^|\s)(!{1,3})(?=\s|$)/) {
            entry.priority = Priority(rawValue: match.1.count) ?? .none
            take(match.range)
        }
        if let match = text.firstMatch(of: /(?:^|\s)[*★](?=\s|$)/) {
            entry.isImportant = true
            take(match.range)
        }
        entry.codes = WorkCode.find(in: text)
        text = WorkCode.remove(from: text)

        while let match = text.firstMatch(of: /(?:(\d{1,3})(분|시간|일)|(하루))\s?전(?:에)?(?:\s?알림)?/) {
            let unit = match.3 != nil ? 1440 : (match.2 == "분" ? 1 : match.2 == "시간" ? 60 : 1440)
            entry.remindBefore.append((match.1.map { Int($0)! } ?? 1) * unit)
            take(match.range)
        }

        var weekday: Int?
        if let match = text.firstMatch(of: /매주\s?([월화수목금토일])요일(?:마다)?|매주\s?([월화수목금토일])(?=\s|$)/) {
            entry.recurrence = Recurrence(frequency: .weekly)
            weekday = (match.1 ?? match.2)?.first.flatMap { DatePhrase.weekdays[$0] }
            take(match.range)
        } else if let match = text.firstMatch(of: /(?:매월|매달)\s?(\d{1,2})일(?:마다)?/) {
            entry.recurrence = Recurrence(frequency: .monthly)
            entry.day = phrase.firstDay(in: "\(match.1)일")?.date
            take(match.range)
        } else if let match = text.firstMatch(of: /매일|평일마다|매주|격주(?:로|마다)?|2주마다|매월|매달|매년/) {
            let word = match.0
            let frequency: Recurrence.Frequency =
                word == "매일" ? .daily
                : word == "평일마다" ? .weekdays
                : word == "매주" ? .weekly
                : word == "매월" || word == "매달" ? .monthly
                : word == "매년" ? .yearly : .biweekly
            entry.recurrence = Recurrence(frequency: frequency)
            take(match.range)
        }

        // "30분 뒤", "2시간 후"는 지금부터 센다.
        if let match = text.firstMatch(of: /(\d{1,3})(분|시간)\s?(?:뒤|후)(?:에)?/) {
            let minutes = Int(match.1)! * (match.2 == "시간" ? 60 : 1)
            let start = phrase.now.addingTimeInterval(Double(minutes) * 60)
            entry.startAt = calendar.date(bySetting: .second, value: 0, of: start) ?? start
            entry.day = calendar.startOfDay(for: entry.startAt!)
            take(match.range)
        }

        var minutes: Int?
        if let match = text.firstMatch(of: /(\d{1,2})시간(?:\s?(\d{1,2})분|\s?(반)(?![가-힣]))?(?:\s?동안)?/) {
            minutes = Int(match.1)! * 60 + (match.2.map { Int($0)! } ?? (match.3 == nil ? 0 : 30))
            take(match.range)
        }

        let times = phrase.times(in: text)
        var clock = times.first
        var endClock: DatePhrase.Time?
        if times.count >= 2, text[times[0].range.upperBound..<times[1].range.lowerBound].wholeMatch(of: /\s*(?:~|-|–|부터|에서)\s*/) != nil {
            endClock = times[1]
            // "오후 3시~5시"의 5시는 앞의 오후를 따른다.
            if let start = clock, let end = endClock, end.hour * 60 + end.minute <= start.hour * 60 + start.minute, end.hour < 12 {
                endClock?.hour += 12
            }
        }
        if let clock {
            var range = clock.range.lowerBound..<(endClock ?? clock).range.upperBound
            range = extend(range, in: text, with: /(?:까지|부터|에)(?=\s|$)/)
            take(range)
        }
        // 시각("3시 30분")을 먼저 떼어 냈으므로 남은 "30분"은 길이다.
        if minutes == nil, let match = text.firstMatch(of: /(\d{1,3})분(?:\s?동안)?(?=\s|$)/) {
            minutes = Int(match.1)!
            take(match.range)
        }

        var isDeadline = input.contains("까지") || input.contains("마감")
        if let day = phrase.firstDay(in: text) {
            entry.day = day.date
            take(extend(day.range, in: text, with: /(?:까지|부터|에|날)(?=\s|$)/))
        } else if let weekday {
            entry.day = phrase.nextWeekday(weekday)
        }

        if let time = clock {
            var day = entry.day ?? calendar.startOfDay(for: phrase.now)
            var start = phrase.at(time, on: day)
            // 날짜 없이 이미 지난 시각을 적으면 다음 날로 본다.
            if entry.day == nil, start < phrase.now {
                day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
                start = phrase.at(time, on: day)
            }
            if entry.recurrence != nil, start < phrase.now, let weekday, DatePhrase.weekdays.values.contains(weekday) {
                day = calendar.date(byAdding: .day, value: 7, to: day) ?? day
                start = phrase.at(time, on: day)
            }
            entry.day = day
            entry.startAt = start
            if let end = endClock {
                let endAt = phrase.at(end, on: day)
                if endAt > start { entry.endAt = endAt }
            }
            clock = nil
        } else if entry.recurrence != nil, entry.day == nil {
            entry.day = calendar.startOfDay(for: phrase.now)
        }

        entry.title = Self.tidy(text)

        let hasEventWord = Self.eventWords.contains { entry.title.contains($0) }
        if entry.endAt != nil || minutes != nil || entry.recurrence != nil { isDeadline = false }
        if !isDeadline, entry.day != nil, entry.ownerName == nil,
            entry.endAt != nil || minutes != nil || entry.recurrence != nil || hasEventWord
        {
            entry.kind = .event
            if let start = entry.startAt, entry.endAt == nil {
                entry.endAt = start.addingTimeInterval(Double(minutes ?? defaultEventMinutes) * 60)
            }
        }
        return entry
    }

    private func extend(_ range: Range<String.Index>, in text: String, with suffix: Regex<Substring>) -> Range<String.Index> {
        guard let match = text[range.upperBound...].prefixMatch(of: suffix) else { return range }
        return range.lowerBound..<match.range.upperBound
    }

    private func project(named name: String) -> Project? {
        func key(_ value: String) -> String { value.lowercased().filter { !$0.isWhitespace } }
        let name = key(name)
        let candidates = projects.filter { !$0.isArchived }
        return candidates.first { key($0.name) == name }
            ?? candidates.first { key($0.name).hasPrefix(name) }
            ?? candidates.first { key($0.name).contains(name) }
    }

    static func tidy(_ text: String) -> String {
        text.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ",.:·-")))
    }
}

/// `R-19` 같은 업무 코드. 한 코드가 여러 스레드와 할 일에 걸쳐 있어서 묶는 기준으로 쓴다.
public enum WorkCode {
    /// 글에 나온 순서대로, 중복 없이.
    public static func find(in text: String) -> [String] {
        var result: [String] = []
        for match in text.matches(of: /([A-Z]{1,5}-\d{1,5})/) where isWhole(match.range, in: text) {
            let code = String(match.1)
            if !result.contains(code) { result.append(code) }
        }
        return result
    }

    public static func remove(from text: String) -> String {
        var text = text
        while let match = text.matches(of: /`?([A-Z]{1,5}-\d{1,5})`?/).first(where: { isWhole($0.range, in: text) }) {
            text.replaceSubrange(match.range, with: " ")
        }
        return text.replacing(/[(\[]\s*[·,\s]*[)\]]/, with: " ").replacing(/(?:\s*·\s*){2,}|\s+·\s+(?=$|\s)/, with: " ")
    }

    private static func isWhole(_ range: Range<String.Index>, in text: String) -> Bool {
        func isWordy(_ character: Character) -> Bool { character.isASCII && (character.isLetter || character.isNumber || character == "-" || character == "_" || character == "/") }
        if range.lowerBound > text.startIndex, isWordy(text[text.index(before: range.lowerBound)]) { return false }
        if range.upperBound < text.endIndex, isWordy(text[range.upperBound]) { return false }
        return true
    }
}
