import Foundation

/// 답글을 보고 스레드가 지금 누구 손에 있는지 판단한다.
public enum ThreadEngine {
    public struct Message: Equatable, Sendable {
        public var authorID: String
        public var authorName: String
        public var text: String
        public var sentAt: Date
        /// 글에서 부른 사람들의 ID와 이름.
        public var mentions: [Person]
        /// 내가 이 글에 확인 표시(✅ 등)를 남겼는지.
        public var isAcknowledged: Bool

        public init(authorID: String, authorName: String, text: String, sentAt: Date, mentions: [Person] = [], isAcknowledged: Bool = false) {
            self.authorID = authorID
            self.authorName = authorName
            self.text = text
            self.sentAt = sentAt
            self.mentions = mentions
            self.isAcknowledged = isAcknowledged
        }
    }

    public struct Verdict: Equatable, Sendable {
        public var state: ThreadState
        public var waitingOn: String?

        public init(state: ThreadState, waitingOn: String? = nil) {
            self.state = state
            self.waitingOn = waitingOn
        }
    }

    /// 처리했다는 뜻으로 쓰는 이모지.
    public static let acknowledgingReactions: Set<String> = ["white_check_mark", "heavy_check_mark", "ballot_box_with_check", "o", "ok_hand"]

    /// messages는 원글을 포함해 시간순. settledAt 이전에 내가 직접 정한 상태는 그 뒤에 온 글만으로 뒤집는다.
    /// 바꿀 근거가 없으면 nil.
    public static func judge(messages: [Message], me: String, current: ThreadState?, settledAt: Date?) -> Verdict? {
        guard let last = messages.last else { return nil }
        let fresh = settledAt.map { date in messages.filter { $0.sentAt > date } } ?? messages
        guard !fresh.isEmpty else { return nil }

        let myLast = messages.last { $0.authorID == me }?.sentAt ?? .distantPast
        // 나를 불렀는데 내가 아직 답하지 않은 글이 하나라도 있으면 내 차례다.
        let isAsked = fresh.contains { message in
            message.authorID != me && message.sentAt > myLast && !message.isAcknowledged && message.mentions.contains { $0.id == me }
        }
        if isAsked { return Verdict(state: .myTurn) }

        if last.authorID == me {
            if let person = last.mentions.last(where: { $0.id != me }), asks(last.text) || messages.count == 1 {
                return Verdict(state: .waiting, waitingOn: person.name)
            }
            if asks(last.text) {
                let other = messages.last { $0.authorID != me }
                return Verdict(state: .waiting, waitingOn: other?.authorName)
            }
            return current == .done ? nil : Verdict(state: .watching)
        }

        // 나를 부르지 않았어도 내가 연 스레드에 온 질문은 내게 온 것이다.
        let isMyThread = messages.first?.authorID == me
        let namesSomeoneElse = !last.mentions.isEmpty
        if isMyThread, last.sentAt > myLast, !last.isAcknowledged, !namesSomeoneElse, asks(last.text) {
            return Verdict(state: .myTurn)
        }
        // 기다리던 사람이 답했거나 다른 사람끼리 이야기하는 중.
        return current == .done || current == .watching ? nil : Verdict(state: .watching)
    }

    /// 답이나 행동을 바라는 글인지.
    static func asks(_ text: String) -> Bool {
        let text = SlackText.plain(text)
        if text.contains("?") || text.contains("？") { return true }
        return text.contains(/부탁|주세요|주시면|주실|바랍니다|요청\s?드|확인\s?필요|회신|알려\s?주|가능하실|할까요|될까요|인가요/)
    }

    /// 원글에서 스레드 제목을 만든다. 첫 의미 있는 줄에서 서식, 코드, 멘션을 걷어 낸다.
    public static func title(from text: String) -> String {
        for line in SlackText.plain(text).components(separatedBy: .newlines) {
            var line = WorkCode.remove(from: line)
            line.replace(/@[가-힣A-Za-z][가-힣A-Za-z0-9._]*(?:\([^)]*\))?(?:\s?(?:팀장님|이사님|님))?,?/, with: " ")
            line.replace(/^\s*(?:안녕하세요|안녕하십니까)[.,!~\s]*/, with: "")
            let title = QuickParser.tidy(line)
            if title.contains(where: { $0.isLetter }), title.count >= 2 {
                return title.count > 60 ? title.prefix(59).trimmingCharacters(in: .whitespaces) + "…" : title
            }
        }
        return "제목 없는 스레드"
    }
}
