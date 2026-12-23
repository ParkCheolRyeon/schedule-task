import Foundation

/// 앱의 모든 로컬 데이터. 값 타입이라 이전 상태를 그대로 들고 있을 수 있어 실행 취소가 단순해진다.
/// 변경은 전부 여기 있는 함수로 하고, 저장소는 두 상태의 차이만 기록한다.
public struct Dataset: Equatable, Sendable {
    public var projects: [Project] = []
    public var threads: [ThreadItem] = []
    public var tasks: [TaskItem] = []
    public var checklist: [ChecklistItem] = []
    public var events: [EventItem] = []
    public var comments: [Comment] = []
    public var files: [FileItem] = []
    public var fileLinks: [FileLink] = []
    public var folders: [WatchedFolder] = []
    public var people: [Person] = []
    public var cursors: [SlackCursor] = []
    public var dismissals: [Dismissal] = []

    public init() {}

    public var isEmpty: Bool {
        projects.isEmpty && threads.isEmpty && tasks.isEmpty && events.isEmpty && files.isEmpty && comments.isEmpty
    }
}

// MARK: - 찾기

extension Dataset {
    public func project(_ id: RecordID?) -> Project? { id.flatMap { id in projects.first { $0.id == id } } }
    public func thread(_ id: RecordID?) -> ThreadItem? { id.flatMap { id in threads.first { $0.id == id } } }
    public func task(_ id: RecordID?) -> TaskItem? { id.flatMap { id in tasks.first { $0.id == id } } }
    public func event(_ id: RecordID?) -> EventItem? { id.flatMap { id in events.first { $0.id == id } } }
    public func file(_ id: RecordID?) -> FileItem? { id.flatMap { id in files.first { $0.id == id } } }

    public func comments(on subject: Subject) -> [Comment] {
        comments.filter { $0.subject == subject }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }

    public func checklist(of taskID: RecordID) -> [ChecklistItem] {
        checklist.filter { $0.taskID == taskID }.sorted { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
    }

    public func files(on subject: Subject) -> [FileItem] {
        let ids = Set(fileLinks.filter { $0.subject == subject }.map(\.fileID))
        return files.filter { ids.contains($0.id) }.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    /// 읽지 않은 남의 답글 수.
    public func unreadCount(of thread: ThreadItem) -> Int {
        let since = thread.lastReadAt ?? .distantPast
        return comments.reduce(0) { count, comment in
            comment.threadID == thread.id && comment.origin == .slack && !comment.isMine && comment.createdAt > since
                ? count + 1 : count
        }
    }
}

// MARK: - 바꾸기

extension Dataset {
    private static func update<T: Identifiable>(_ list: inout [T], _ id: T.ID, _ change: (inout T) -> Void) {
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[index])
    }

    public mutating func updateProject(_ id: RecordID, _ change: (inout Project) -> Void) { Self.update(&projects, id, change) }
    public mutating func updateEvent(_ id: RecordID, _ change: (inout EventItem) -> Void) { Self.update(&events, id, change) }
    public mutating func updateFile(_ id: RecordID, _ change: (inout FileItem) -> Void) { Self.update(&files, id, change) }
    public mutating func updateComment(_ id: RecordID, _ change: (inout Comment) -> Void) { Self.update(&comments, id, change) }
    public mutating func updateChecklist(_ id: RecordID, _ change: (inout ChecklistItem) -> Void) { Self.update(&checklist, id, change) }

    /// 상태를 바꾸면 지금 보이는 마지막 글까지 확인한 것으로 남긴다.
    public mutating func updateThread(_ id: RecordID, _ change: (inout ThreadItem) -> Void) {
        Self.update(&threads, id) { thread in
            let before = thread.state
            change(&thread)
            if thread.state != before { thread.settledAt = thread.lastActivityAt }
            if thread.state != .waiting { thread.waitingOn = nil }
        }
    }

    /// 마감이 바뀌면 이력을, 상태가 완료로 바뀌면 완료 시각을 남긴다.
    public mutating func updateTask(_ id: RecordID, now: Date = .now, reason: String = "", _ change: (inout TaskItem) -> Void) {
        Self.update(&tasks, id) { task in
            let before = task
            change(&task)
            if task.dueAt == nil { task.dueHasTime = false }
            if before.dueAt != nil, before.dueAt != task.dueAt {
                task.dueHistory.append(DueChange(from: before.dueAt, to: task.dueAt, at: now, reason: reason))
            }
            if before.status != task.status {
                task.completedAt = task.status == .done ? now : nil
            }
        }
    }

    /// 스레드를 처리했다고 표시한다. 다음 차례가 있으면 그 사람을 기다리는 상태로 넘긴다.
    public mutating func passThread(_ id: RecordID, to state: ThreadState, waitingOn: String? = nil, now: Date = .now) {
        updateThread(id) { thread in
            thread.state = state
            thread.settledAt = thread.lastActivityAt
            thread.waitingOn = waitingOn
            thread.lastReadAt = thread.lastActivityAt
            if state == .done {
                thread.followUpOn = nil
                thread.nextAction = nil
            }
        }
        if state != .myTurn { resolveMentions(inThread: id, now: now) }
    }

    public mutating func markRead(_ id: RecordID) {
        Self.update(&threads, id) { $0.lastReadAt = $0.lastActivityAt }
    }

    public mutating func resolveMentions(inThread id: RecordID, now: Date = .now) {
        for index in comments.indices where comments[index].threadID == id && comments[index].needsMe {
            comments[index].resolvedAt = now
        }
    }
}

// MARK: - 지우기 (저장소의 외래 키 규칙과 같은 결과를 내야 한다)

extension Dataset {
    public mutating func deleteTask(_ id: RecordID) {
        tasks.removeAll { $0.id == id }
        checklist.removeAll { $0.taskID == id }
        comments.removeAll { $0.taskID == id }
        fileLinks.removeAll { $0.taskID == id }
    }

    public mutating func deleteThread(_ id: RecordID, now: Date = .now) {
        if let thread = thread(id), let channel = thread.slackChannelID, let ts = thread.slackTS { dismiss(Dismissal.thread(channel: channel, ts: ts), now) }
        threads.removeAll { $0.id == id }
        comments.removeAll { $0.threadID == id }
        fileLinks.removeAll { $0.threadID == id }
        for index in tasks.indices where tasks[index].threadID == id { tasks[index].threadID = nil }
        for index in events.indices where events[index].threadID == id { events[index].threadID = nil }
    }

    public mutating func deleteEvent(_ id: RecordID) {
        events.removeAll { $0.id == id }
        comments.removeAll { $0.eventID == id }
        fileLinks.removeAll { $0.eventID == id }
    }

    /// 목록에서만 뺀다. 디스크의 파일은 건드리지 않는다.
    public mutating func deleteFile(_ id: RecordID, now: Date = .now) {
        if let slackID = file(id)?.slackFileID { dismiss(Dismissal.slackFile(slackID), now) }
        if let path = file(id)?.path { dismiss(Dismissal.path(path), now) }
        files.removeAll { $0.id == id }
        fileLinks.removeAll { $0.fileID == id }
    }

    private mutating func dismiss(_ key: String, _ now: Date) {
        restore(key)
        dismissals.append(Dismissal(id: key, dismissedAt: now))
    }

    /// 다시 넣기로 했을 때 치운 기록을 지운다.
    mutating func restore(_ key: String) { dismissals.removeAll { $0.id == key } }
    public mutating func restore(path: String) { restore(Dismissal.path(path)) }
    public func isDismissed(path: String) -> Bool { dismissals.contains { $0.id == Dismissal.path(path) } }

    /// 프로젝트만 없애고 안에 있던 항목은 "프로젝트 없음"으로 남긴다.
    public mutating func deleteProject(_ id: RecordID) {
        projects.removeAll { $0.id == id }
        for index in threads.indices where threads[index].projectID == id { threads[index].projectID = nil }
        for index in tasks.indices where tasks[index].projectID == id { tasks[index].projectID = nil }
        for index in events.indices where events[index].projectID == id { events[index].projectID = nil }
        for index in files.indices where files[index].projectID == id { files[index].projectID = nil }
        for index in folders.indices where folders[index].projectID == id { folders[index].projectID = nil }
    }

    public mutating func link(file fileID: RecordID, to subject: Subject) {
        guard !fileLinks.contains(where: { $0.fileID == fileID && $0.subject == subject }) else { return }
        fileLinks.append(FileLink(fileID: fileID, subject: subject))
    }

    public mutating func unlink(file fileID: RecordID, from subject: Subject) {
        fileLinks.removeAll { $0.fileID == fileID && $0.subject == subject }
    }
}

// MARK: - 반복 일정 고치기

extension Dataset {
    public enum EventScope: Sendable { case thisOne, all }

    /// 반복 일정의 한 회차만 바꾸면 그 회차를 떼어 내 따로 만든다. 바뀐 일정의 ID를 돌려준다.
    @discardableResult
    public mutating func moveEvent(_ id: RecordID, occurrence: Date, to start: Date, end: Date, scope: EventScope) -> RecordID? {
        guard let event = event(id) else { return nil }
        if event.recurrence != nil, scope == .thisOne {
            var single = event
            single.id = newID()
            single.recurrence = nil
            single.exceptions = []
            single.startAt = start
            single.endAt = end
            updateEvent(id) { $0.exceptions.append(occurrence) }
            events.append(single)
            return single.id
        }
        let shift = start.timeIntervalSince(occurrence)
        updateEvent(id) { event in
            event.startAt = event.startAt.addingTimeInterval(shift)
            event.endAt = event.startAt.addingTimeInterval(end.timeIntervalSince(start))
            event.exceptions = event.exceptions.map { $0.addingTimeInterval(shift) }
        }
        return id
    }

    public mutating func deleteEvent(_ id: RecordID, occurrence: Date, scope: EventScope) {
        guard let event = event(id) else { return }
        if event.recurrence != nil, scope == .thisOne {
            updateEvent(id) { $0.exceptions.append(occurrence) }
        } else {
            deleteEvent(id)
        }
    }
}

// MARK: - 실행 취소

extension Dataset {
    /// before에서 after로 간 변경만 되돌린다. 그 뒤에 생긴 다른 변경(예: 슬랙 동기화)은 그대로 둔다.
    public mutating func revert(from after: Dataset, to before: Dataset) {
        Self.revert(&projects, after.projects, before.projects)
        Self.revert(&threads, after.threads, before.threads)
        Self.revert(&tasks, after.tasks, before.tasks)
        Self.revert(&checklist, after.checklist, before.checklist)
        Self.revert(&events, after.events, before.events)
        Self.revert(&comments, after.comments, before.comments)
        Self.revert(&files, after.files, before.files)
        Self.revert(&fileLinks, after.fileLinks, before.fileLinks)
        Self.revert(&folders, after.folders, before.folders)
        Self.revert(&people, after.people, before.people)
        Self.revert(&cursors, after.cursors, before.cursors)
        Self.revert(&dismissals, after.dismissals, before.dismissals)
    }

    private static func revert<T: Identifiable & Equatable>(_ current: inout [T], _ after: [T], _ before: [T]) where T.ID == RecordID {
        guard after != before else { return }
        let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let new = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        current.removeAll { old[$0.id] == nil && new[$0.id] != nil }
        for index in current.indices {
            let id = current[index].id
            if let original = old[id], original != new[id] { current[index] = original }
        }
        let present = Set(current.map(\.id))
        current += before.filter { new[$0.id] == nil && !present.contains($0.id) }
    }
}
