import Foundation

/// 긴 공지 글에서 담당자별 할 일을 뽑는다.
///
///     @홍길동 님
///     • 12/18(금): 안내 페이지 교체 `R-09`
///     • 12/11(금):
///         ◦ 이메일 발송 `R-10`
///
/// 담당자 줄이 나오면 그 아래 불릿은 그 사람 몫이고, 날짜만 있는 불릿은 하위 불릿의 날짜가 된다.
public struct MessageImporter {
    public struct Candidate: Identifiable, Equatable, Sendable {
        public var id = newID()
        public var title: String
        public var notes: String = ""
        public var codes: [String]
        public var ownerName: String
        public var isMine: Bool
        public var dueAt: Date?
        public var dueHasTime: Bool
        public var isDone: Bool

        public static func == (lhs: Candidate, rhs: Candidate) -> Bool {
            lhs.title == rhs.title && lhs.notes == rhs.notes && lhs.codes == rhs.codes && lhs.ownerName == rhs.ownerName
                && lhs.isMine == rhs.isMine && lhs.dueAt == rhs.dueAt && lhs.dueHasTime == rhs.dueHasTime && lhs.isDone == rhs.isDone
        }
    }

    public var phrase: DatePhrase
    public var myName: String

    public init(calendar: Calendar = .current, now: Date = .now, myName: String) {
        phrase = DatePhrase(calendar: calendar, now: now)
        self.myName = myName
    }

    private struct Line {
        var depth: Int
        var isBullet: Bool
        /// 줄 전체에 취소선이 그어졌는지. 끝낸 일로 본다.
        var isStruck = false
        var text: String
    }

    private struct When {
        var date: Date
        var hasTime: Bool
        var rest: String
    }

    public func candidates(in message: String) -> [Candidate] {
        var result: [Candidate] = []
        var owner: String?
        var sectionDate: When?
        var sectionIsDone = false
        var parentDate: (depth: Int, when: When)?
        var parentTask: (depth: Int, index: Int)?

        for raw in message.components(separatedBy: .newlines) {
            guard let line = parse(raw) else { continue }

            if !line.isBullet {
                parentDate = nil
                parentTask = nil
                if let names = leadingMentions(line.text) {
                    owner = names.names.joined(separator: ", ")
                    sectionDate = nil
                    sectionIsDone = false
                    continue
                }
                if let when = leadingDate(line.text), when.rest.count <= 6 {
                    sectionDate = when
                    sectionIsDone = false
                } else if isHeading(raw) {
                    sectionDate = nil
                    sectionIsDone = line.text.contains("완료")
                }
                continue
            }

            if let parent = parentDate, line.depth <= parent.depth { parentDate = nil }
            if let parent = parentTask, line.depth <= parent.depth { parentTask = nil }

            // "→ @홍길동"만 있는 줄은 바로 위 할 일의 담당자다.
            if let match = line.text.wholeMatch(of: /(?:→|->)\s*(@.+)/), let mentions = leadingMentions(String(match.1)), let last = result.indices.last {
                assign(mentions.names, to: &result[last])
                continue
            }
            if parentTask != nil, let parent = parentTask {
                let note = clean(line.text)
                result[parent.index].notes += (result[parent.index].notes.isEmpty ? "" : "\n") + note
                continue
            }
            if let when = leadingDate(line.text), clean(when.rest).isEmpty {
                parentDate = (line.depth, when)
                continue
            }

            var text = line.text
            var isDone = sectionIsDone || line.isStruck
            if let match = text.prefixMatch(of: /\(?완료\)?[)\s:]\s*/) {
                isDone = true
                text.removeSubrange(match.range)
            }

            var due: Date?
            var hasTime = false
            if let when = leadingDate(text) {
                (due, hasTime, text) = (when.date, when.hasTime, when.rest)
            } else if let day = phrase.days(in: text).last {
                due = day.date
                if let time = phrase.times(in: String(text[day.range.upperBound...])).first {
                    due = phrase.at(time, on: day.date)
                    hasTime = true
                }
            } else if let when = parentDate?.when ?? sectionDate {
                (due, hasTime) = (when.date, when.hasTime)
            } else if let match = text.prefixMatch(of: /바로\s?:\s*/) {
                due = phrase.calendar.startOfDay(for: phrase.now)
                text.removeSubrange(match.range)
            }

            let inline = mentions(in: text)
            let title = clean(text)
            guard title.count >= 2 else { continue }
            var candidate = Candidate(
                title: title, codes: WorkCode.find(in: text), ownerName: owner ?? "", isMine: false,
                dueAt: due, dueHasTime: hasTime, isDone: isDone)
            assign(owner.map { [$0] } ?? [], to: &candidate)
            if let first = inline.first, owner == nil || text.contains(/@\S+(?:\s?님)?\s*[)]?\s*$/) { assign([first], to: &candidate) }
            result.append(candidate)
            parentTask = (line.depth, result.count - 1)
        }
        return result.filter { !$0.ownerName.isEmpty || $0.dueAt != nil || !$0.codes.isEmpty }
    }

    private func assign(_ names: [String], to candidate: inout Candidate) {
        guard !names.isEmpty else { return }
        candidate.ownerName = names.joined(separator: ", ")
        candidate.isMine = !myName.isEmpty && candidate.ownerName.contains(myName)
    }

    private func isHeading(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "*_>")))
        return text.hasPrefix("[") || raw.trimmingCharacters(in: .whitespaces).hasPrefix("*") || raw.trimmingCharacters(in: .whitespaces).hasPrefix("_*")
    }

    /// 들여쓰기와 불릿을 떼고 슬랙 서식을 걷어 낸다.
    private func parse(_ raw: String) -> Line? {
        var text = raw.replacingOccurrences(of: "```", with: "").replacingOccurrences(of: "\u{FE0E}", with: "")
        text = SlackText.plain(text)
        let indent = text.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let isStruck = raw.wholeMatch(of: /[\s•◦▪▸‣●○■□・·–-]*~[^~]+~\s*/) != nil
        if let match = text.prefixMatch(of: /(?:([•◦▪▸‣●○■□・·])\s*|([-–])\s+|(\d{1,2}|[a-z])[.)]\s+)/) {
            // 복사 과정에서 들여쓰기가 사라져도 불릿 모양으로 깊이를 짐작한다.
            let shape = switch match.1 { case "◦", "○": 1; case "▪", "■", "□": 2; default: 0 }
            text.removeSubrange(match.range)
            return Line(depth: max(indent, shape * 4), isBullet: true, isStruck: isStruck, text: text.trimmingCharacters(in: .whitespaces))
        }
        return Line(depth: indent, isBullet: false, text: text)
    }

    private func mentions(in text: String) -> [String] {
        text.matches(of: /@([가-힣A-Za-z][가-힣A-Za-z0-9._]*)/).map { stripTitle(String($0.1)) }
    }

    /// "@홍길동 님", "@홍길동(개발팀) 팀장님, @김철수 님"처럼 담당자로 시작하는 줄.
    private func leadingMentions(_ text: String) -> (names: [String], rest: String)? {
        var rest = Substring(text)
        var names: [String] = []
        while let match = rest.prefixMatch(of: /[\s,·&]*@([가-힣A-Za-z][가-힣A-Za-z0-9._]*)(?:\([^)]*\))?(?:\s?(?:팀장님|이사님|대표님|님))?\s*/) {
            names.append(stripTitle(String(match.1)))
            rest = rest[match.range.upperBound...]
        }
        return names.isEmpty ? nil : (names, String(rest))
    }

    private func stripTitle(_ name: String) -> String {
        for title in ["팀장님", "이사님", "대표님", "님"] where name.hasSuffix(title) && name.count > title.count + 1 {
            return String(name.dropLast(title.count))
        }
        return name
    }

    /// "12/18(금) 0시: …", "12/16~12/23: …", "12/21(월)까지 …"처럼 날짜로 시작하는 줄.
    private func leadingDate(_ text: String) -> When? {
        guard var day = phrase.days(in: text).first, text[..<day.range.lowerBound].allSatisfy({ $0 == " " || $0 == "[" || $0 == "(" }) else { return nil }
        var rest = text[day.range.upperBound...]
        // 기간이면 끝나는 날을 마감으로 본다.
        if let tilde = rest.prefixMatch(of: /\s*[~–-]\s*/) {
            let tail = String(rest[tilde.range.upperBound...])
            if let end = phrase.days(in: tail).first, end.range.lowerBound == tail.startIndex {
                day.date = end.date
                rest = Substring(String(tail[end.range.upperBound...]))
            } else {
                rest = rest[tilde.range.upperBound...]
            }
        }
        var tail = String(rest)
        var hasTime = false
        var date = day.date
        if let time = phrase.times(in: tail).first, tail[..<time.range.lowerBound].allSatisfy({ $0 == " " }) {
            date = phrase.at(time, on: day.date)
            hasTime = true
            tail = String(tail[time.range.upperBound...])
        }
        if let match = tail.prefixMatch(of: /\s*(?:까지|이후|전까지|전|부터|오전|오후|중)?\s*[\])]?\s*[:：]?\s*/) { tail.removeSubrange(match.range) }
        return When(date: date, hasTime: hasTime, rest: tail)
    }

    private func clean(_ text: String) -> String {
        var text = WorkCode.remove(from: text)
        text.replace(/[(\[]?\s*,?\s*@[가-힣A-Za-z][가-힣A-Za-z0-9._]*(?:\([^)]*\))?(?:\s?(?:팀장님|이사님|님))?\s*[)\]]?/, with: " ")
        text.replace(/\s+([,.)])/, with: { String($0.1) })
        return QuickParser.tidy(text)
    }
}
