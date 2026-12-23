import Foundation

public typealias RecordID = String

public func newID() -> RecordID { UUID().uuidString }

/// 프로젝트(TF)를 구분하는 실 색. 천연 염색 이름을 그대로 쓴다.
/// 붉은색(홍화)은 "내 차례 / 지남 / 지금"에만 쓰므로 프로젝트 색에서 제외한다.
public enum Dye: String, Codable, CaseIterable, Sendable {
    case jjok, chija, ssuk, jacho, ok, gammul

    public var name: String {
        switch self {
        case .jjok: "쪽"
        case .chija: "치자"
        case .ssuk: "쑥"
        case .jacho: "자초"
        case .ok: "옥"
        case .gammul: "감물"
        }
    }
}

public struct Project: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var name: String
    public var dye: Dye
    public var slackChannelID: String?
    public var sortOrder: Int
    public var isArchived: Bool
    public var createdAt: Date

    public init(
        id: RecordID = newID(), name: String, dye: Dye, slackChannelID: String? = nil,
        sortOrder: Int = 0, isArchived: Bool = false, createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.dye = dye
        self.slackChannelID = slackChannelID
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.createdAt = createdAt
    }
}

/// 스레드가 지금 누구 손에 있는지.
public enum ThreadState: String, Codable, CaseIterable, Sendable {
    case myTurn, waiting, watching, done

    public var label: String {
        switch self {
        case .myTurn: "내 차례"
        case .waiting: "답변 대기"
        case .watching: "지켜보는 중"
        case .done: "완료"
        }
    }
}

public struct ThreadItem: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var projectID: RecordID?
    public var title: String
    public var summary: String
    public var codes: [String]
    public var authorName: String
    public var state: ThreadState
    /// 어느 시각의 글까지 보고 상태를 정했는지. 이보다 새 답글이 오면 다시 판단한다.
    /// 버튼을 누른 시각이 아니라 그때 보이던 마지막 글의 시각이라, 그사이 도착한 답글을 놓치지 않는다.
    public var settledAt: Date
    public var waitingOn: String?
    public var nextAction: String?
    /// 다시 확인할 날(하루 단위).
    public var followUpOn: Date?
    public var lastActivityAt: Date
    public var lastReadAt: Date?
    public var replyCount: Int
    public var isImportant: Bool
    public var permalink: String?
    public var slackChannelID: String?
    public var slackTS: String?
    public var createdAt: Date

    public init(
        id: RecordID = newID(), projectID: RecordID? = nil, title: String, summary: String = "",
        codes: [String] = [], authorName: String = "", state: ThreadState = .watching,
        settledAt: Date? = nil, waitingOn: String? = nil, nextAction: String? = nil,
        followUpOn: Date? = nil, lastActivityAt: Date = .now, lastReadAt: Date? = nil,
        replyCount: Int = 0, isImportant: Bool = false, permalink: String? = nil,
        slackChannelID: String? = nil, slackTS: String? = nil, createdAt: Date = .now
    ) {
        self.id = id
        self.projectID = projectID
        self.title = title
        self.summary = summary
        self.codes = codes
        self.authorName = authorName
        self.state = state
        self.settledAt = settledAt ?? lastActivityAt
        self.waitingOn = waitingOn
        self.nextAction = nextAction
        self.followUpOn = followUpOn
        self.lastActivityAt = lastActivityAt
        self.lastReadAt = lastReadAt
        self.replyCount = replyCount
        self.isImportant = isImportant
        self.permalink = permalink
        self.slackChannelID = slackChannelID
        self.slackTS = slackTS
        self.createdAt = createdAt
    }
}

public enum TaskStatus: String, Codable, CaseIterable, Sendable {
    case todo, doing, waiting, done

    public var label: String {
        switch self {
        case .todo: "할 일"
        case .doing: "진행 중"
        case .waiting: "대기"
        case .done: "완료"
        }
    }
}

public enum Priority: Int, Codable, CaseIterable, Comparable, Sendable {
    case none = 0, low, medium, high

    public static func < (lhs: Priority, rhs: Priority) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .none: "없음"
        case .low: "낮음"
        case .medium: "보통"
        case .high: "높음"
        }
    }
}

/// 마감일이 바뀐 기록. "언제 왜 밀렸는지"를 남긴다.
public struct DueChange: Codable, Hashable, Sendable {
    public var from: Date?
    public var to: Date?
    public var at: Date
    public var reason: String

    public init(from: Date?, to: Date?, at: Date, reason: String = "") {
        self.from = from
        self.to = to
        self.at = at
        self.reason = reason
    }
}

public struct TaskItem: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var projectID: RecordID?
    public var threadID: RecordID?
    public var title: String
    public var notes: String
    public var codes: [String]
    public var status: TaskStatus
    public var priority: Priority
    public var isImportant: Bool
    public var ownerName: String
    public var isMine: Bool
    public var dueAt: Date?
    public var dueHasTime: Bool
    /// 캘린더에 잡아 둔 작업 시간.
    public var plannedStartAt: Date?
    public var plannedMinutes: Int
    /// 마감 몇 분 전에 알릴지. 시간이 있는 마감에만 쓴다.
    public var remindBefore: [Int]
    public var dueHistory: [DueChange]
    public var completedAt: Date?
    public var sortOrder: Double
    public var createdAt: Date

    public init(
        id: RecordID = newID(), projectID: RecordID? = nil, threadID: RecordID? = nil,
        title: String, notes: String = "", codes: [String] = [], status: TaskStatus = .todo,
        priority: Priority = .none, isImportant: Bool = false, ownerName: String = "",
        isMine: Bool = true, dueAt: Date? = nil, dueHasTime: Bool = false,
        plannedStartAt: Date? = nil, plannedMinutes: Int = 60, remindBefore: [Int] = [],
        dueHistory: [DueChange] = [], completedAt: Date? = nil, sortOrder: Double = 0,
        createdAt: Date = .now
    ) {
        self.id = id
        self.projectID = projectID
        self.threadID = threadID
        self.title = title
        self.notes = notes
        self.codes = codes
        self.status = status
        self.priority = priority
        self.isImportant = isImportant
        self.ownerName = ownerName
        self.isMine = isMine
        self.dueAt = dueAt
        self.dueHasTime = dueHasTime
        self.plannedStartAt = plannedStartAt
        self.plannedMinutes = plannedMinutes
        self.remindBefore = remindBefore
        self.dueHistory = dueHistory
        self.completedAt = completedAt
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    public var isDone: Bool { status == .done }

    /// 마감이 지났는지. 시간이 없는 마감은 그날이 끝나야 지난 것으로 본다.
    public func isOverdue(now: Date, calendar: Calendar) -> Bool {
        guard !isDone, let dueAt else { return false }
        if dueHasTime { return dueAt < now }
        return calendar.startOfDay(for: dueAt) < calendar.startOfDay(for: now)
    }
}

public struct ChecklistItem: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var taskID: RecordID
    public var title: String
    public var isDone: Bool
    public var sortOrder: Double

    public init(id: RecordID = newID(), taskID: RecordID, title: String, isDone: Bool = false, sortOrder: Double = 0) {
        self.id = id
        self.taskID = taskID
        self.title = title
        self.isDone = isDone
        self.sortOrder = sortOrder
    }
}

public struct EventItem: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var projectID: RecordID?
    public var threadID: RecordID?
    public var title: String
    public var startAt: Date
    /// 종일 일정은 마지막 날의 다음 날 0시(끝 시각 미포함).
    public var endAt: Date
    public var isAllDay: Bool
    public var location: String
    public var notes: String
    public var recurrence: Recurrence?
    /// 반복에서 빠진 회차의 시작 시각.
    public var exceptions: [Date]
    public var remindBefore: [Int]
    public var createdAt: Date

    public init(
        id: RecordID = newID(), projectID: RecordID? = nil, threadID: RecordID? = nil,
        title: String, startAt: Date, endAt: Date, isAllDay: Bool = false, location: String = "",
        notes: String = "", recurrence: Recurrence? = nil, exceptions: [Date] = [],
        remindBefore: [Int] = [], createdAt: Date = .now
    ) {
        self.id = id
        self.projectID = projectID
        self.threadID = threadID
        self.title = title
        self.startAt = startAt
        self.endAt = endAt
        self.isAllDay = isAllDay
        self.location = location
        self.notes = notes
        self.recurrence = recurrence
        self.exceptions = exceptions
        self.remindBefore = remindBefore
        self.createdAt = createdAt
    }

    public var duration: TimeInterval { endAt.timeIntervalSince(startAt) }
}

/// 댓글과 파일이 어디에 붙어 있는지.
public enum Subject: Hashable, Sendable {
    case thread(RecordID)
    case task(RecordID)
    case event(RecordID)
}

public enum CommentOrigin: String, Codable, Sendable {
    /// 슬랙에서 온 답글
    case slack
    /// 나만 보는 메모
    case memo
}

public struct Comment: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var threadID: RecordID?
    public var taskID: RecordID?
    public var eventID: RecordID?
    public var origin: CommentOrigin
    public var authorName: String
    public var isMine: Bool
    public var mentionsMe: Bool
    public var body: String
    public var slackTS: String?
    /// 처리했다고 표시한 시각.
    public var resolvedAt: Date?
    public var createdAt: Date

    public init(
        id: RecordID = newID(), subject: Subject, origin: CommentOrigin = .memo, authorName: String = "",
        isMine: Bool = true, mentionsMe: Bool = false, body: String, slackTS: String? = nil,
        resolvedAt: Date? = nil, createdAt: Date = .now
    ) {
        self.id = id
        switch subject {
        case .thread(let id): threadID = id
        case .task(let id): taskID = id
        case .event(let id): eventID = id
        }
        self.origin = origin
        self.authorName = authorName
        self.isMine = isMine
        self.mentionsMe = mentionsMe
        self.body = body
        self.slackTS = slackTS
        self.resolvedAt = resolvedAt
        self.createdAt = createdAt
    }

    public var subject: Subject? {
        if let threadID { return .thread(threadID) }
        if let taskID { return .task(taskID) }
        if let eventID { return .event(eventID) }
        return nil
    }

    /// 나를 부른 남의 글인데 아직 처리하지 않은 것.
    public var needsMe: Bool { mentionsMe && !isMine && resolvedAt == nil }
}

public struct FileItem: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var projectID: RecordID?
    public var name: String
    /// 이 맥에 있는 위치. 슬랙에만 있는 파일은 nil.
    public var path: String?
    /// 파일을 옮기거나 이름을 바꿔도 찾아가기 위한 북마크.
    public var bookmark: Data?
    public var slackFileID: String?
    public var sizeBytes: Int64?
    public var modifiedAt: Date
    public var sharedBy: String?
    public var isPinned: Bool
    public var isMissing: Bool
    public var addedAt: Date

    public init(
        id: RecordID = newID(), projectID: RecordID? = nil, name: String, path: String? = nil,
        bookmark: Data? = nil, slackFileID: String? = nil, sizeBytes: Int64? = nil,
        modifiedAt: Date = .now, sharedBy: String? = nil, isPinned: Bool = false,
        isMissing: Bool = false, addedAt: Date = .now
    ) {
        self.id = id
        self.projectID = projectID
        self.name = name
        self.path = path
        self.bookmark = bookmark
        self.slackFileID = slackFileID
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
        self.sharedBy = sharedBy
        self.isPinned = isPinned
        self.isMissing = isMissing
        self.addedAt = addedAt
    }

    public var isLocal: Bool { path != nil }
}

public struct FileLink: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var fileID: RecordID
    public var threadID: RecordID?
    public var taskID: RecordID?
    public var eventID: RecordID?

    public init(id: RecordID = newID(), fileID: RecordID, subject: Subject) {
        self.id = id
        self.fileID = fileID
        switch subject {
        case .thread(let id): threadID = id
        case .task(let id): taskID = id
        case .event(let id): eventID = id
        }
    }

    public var subject: Subject? {
        if let threadID { return .thread(threadID) }
        if let taskID { return .task(taskID) }
        if let eventID { return .event(eventID) }
        return nil
    }
}

public struct WatchedFolder: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var projectID: RecordID?
    public var path: String
    public var bookmark: Data?
    /// true면 폴더의 모든 파일을 목록에 넣고, false면 슬랙에서 공유된 파일의 내려받은 사본만 찾는다.
    public var importsAll: Bool
    public var addedAt: Date

    public init(
        id: RecordID = newID(), projectID: RecordID? = nil, path: String, bookmark: Data? = nil, importsAll: Bool = true, addedAt: Date = .now
    ) {
        self.id = id
        self.projectID = projectID
        self.path = path
        self.bookmark = bookmark
        self.importsAll = importsAll
        self.addedAt = addedAt
    }
}

/// 슬랙 사용자 ID와 이름. 멘션을 이름으로 바꿀 때 쓴다.
public struct Person: Codable, Identifiable, Hashable, Sendable {
    public var id: RecordID
    public var name: String

    public init(id: RecordID, name: String) {
        self.id = id
        self.name = name
    }
}

/// 채널별로 어디까지 가져왔는지.
public struct SlackCursor: Codable, Identifiable, Hashable, Sendable {
    /// 채널 ID
    public var id: RecordID
    public var latestTS: String
    public var syncedAt: Date

    public init(id: RecordID, latestTS: String, syncedAt: Date) {
        self.id = id
        self.latestTS = latestTS
        self.syncedAt = syncedAt
    }
}

/// 사용자가 목록에서 치운 항목. 슬랙 동기화나 폴더 훑기가 다시 만들지 않게 기억한다.
public struct Dismissal: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var dismissedAt: Date

    public init(id: String, dismissedAt: Date) {
        self.id = id
        self.dismissedAt = dismissedAt
    }

    static func thread(channel: String, ts: String) -> String { "thread:\(channel):\(ts)" }
    static func slackFile(_ id: String) -> String { "slackFile:\(id)" }
    static func path(_ path: String) -> String { "path:\(path)" }
}
