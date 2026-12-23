import AppKit
import GadakCore
import Observation
import SwiftUI

enum Screen: Hashable {
    case today, calendar, threads, tasks, comments, files
    case project(RecordID)
}

/// 오른쪽 상세 패널에 열린 항목.
enum Selection: Hashable {
    case thread(RecordID)
    case task(RecordID)
    case file(RecordID)
}

enum Overlay: Identifiable {
    case quickAdd, search, importMessage, newProject, welcome
    var id: Self { self }
}

struct Toast: Equatable {
    var text: String
    var id = UUID()
}

/// 자주 찾는 관계를 미리 묶어 둔다. 데이터가 바뀔 때 한 번만 만든다.
struct DataIndex {
    var projects: [RecordID: Project] = [:]
    var threads: [RecordID: ThreadItem] = [:]
    var tasks: [RecordID: TaskItem] = [:]
    var comments: [Subject: [Comment]] = [:]
    var unread: [RecordID: Int] = [:]
    var tasksByThread: [RecordID: [TaskItem]] = [:]
    var files: [Subject: [FileItem]] = [:]
    var checklist: [RecordID: [ChecklistItem]] = [:]
    var threadsByCode: [String: [ThreadItem]] = [:]
    var tasksByCode: [String: [TaskItem]] = [:]

    init() {}

    init(_ data: Dataset) {
        projects = Dictionary(data.projects.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        threads = Dictionary(data.threads.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        tasks = Dictionary(data.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for comment in data.comments.sorted(by: { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }) {
            guard let subject = comment.subject else { continue }
            comments[subject, default: []].append(comment)
            if let id = comment.threadID, comment.origin == .slack, !comment.isMine, comment.createdAt > threads[id]?.lastReadAt ?? .distantPast {
                unread[id, default: 0] += 1
            }
        }
        for task in data.tasks {
            if let id = task.threadID { tasksByThread[id, default: []].append(task) }
            for code in task.codes { tasksByCode[code, default: []].append(task) }
        }
        for thread in data.threads { for code in thread.codes { threadsByCode[code, default: []].append(thread) } }
        let filesByID = Dictionary(data.files.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for link in data.fileLinks {
            if let subject = link.subject, let file = filesByID[link.fileID] { files[subject, default: []].append(file) }
        }
        for key in files.keys { files[key]?.sort { $0.modifiedAt > $1.modifiedAt } }
        for item in data.checklist.sorted(by: { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }) { checklist[item.taskID, default: []].append(item) }
    }
}

@Observable
public final class AppModel {
    private(set) var data: Dataset
    private(set) var index: DataIndex
    private(set) var now: Date

    public let preferences: Preferences
    let calendars: CalendarService
    let notifications: NotificationService
    let slack: SlackService

    var screen: Screen = .today
    var selection: Selection?
    var overlay: Overlay?
    var toast: Toast?
    var errorMessage: String?
    var calendarDate: Date
    /// 폴더를 훑다가 알려야 할 일(읽을 수 없음, 파일이 너무 많음).
    private(set) var folderNotices: [RecordID: String] = [:]

    @ObservationIgnored var undoManager: UndoManager?
    @ObservationIgnored let supportFolder: URL?
    @ObservationIgnored private let storage: Storage
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var watchedPaths: [String] = []
    @ObservationIgnored private var hotKey: HotKey?
    @ObservationIgnored private var isScanning = false
    @ObservationIgnored var popoverClosedAt = Date.distantPast
    @ObservationIgnored var openQuickPanel: (() -> Void)?
    @ObservationIgnored var showMainWindow: (() -> Void)?

    init(
        storage: Storage, preferences: Preferences, calendars: CalendarService, notifications: NotificationService, slack: SlackService,
        supportFolder: URL?, now: Date = .now
    ) throws {
        self.storage = storage
        self.preferences = preferences
        self.calendars = calendars
        self.notifications = notifications
        self.slack = slack
        self.supportFolder = supportFolder
        self.now = now
        calendarDate = now
        let data = try storage.load()
        self.data = data
        index = DataIndex(data)
    }

    var calendar: Calendar { preferences.calendar }
    var clock: KoreanClock { KoreanClock(now: now, calendar: calendar) }
    var activeProjects: [Project] { data.projects.filter { !$0.isArchived }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) } }

    func project(_ id: RecordID?) -> Project? { id.flatMap { index.projects[$0] } }

    // MARK: - 바꾸기

    /// 모든 변경은 여기를 지난다. 저장에 성공해야 화면에 반영하므로 화면과 디스크가 어긋나지 않는다.
    func change(_ name: String, canUndo: Bool = true, _ body: (inout Dataset) -> Void) {
        let before = data
        var after = data
        body(&after)
        guard commit(after) else { return }
        if canUndo { registerUndo(name, from: after, to: before) }
    }

    @discardableResult
    private func commit(_ next: Dataset) -> Bool {
        guard next != data else { return false }
        do {
            try storage.save(from: data, to: next)
        } catch {
            errorMessage = "저장하지 못했습니다. 방금 바꾼 내용은 반영되지 않았습니다.\n\(error.localizedDescription)"
            return false
        }
        data = next
        index = DataIndex(next)
        dataDidChange()
        return true
    }

    private func registerUndo(_ name: String, from after: Dataset, to before: Dataset) {
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                var next = model.data
                next.revert(from: after, to: before)
                if model.commit(next) { model.registerUndo(name, from: before, to: after) }
            }
        }
        undoManager?.setActionName(name)
    }

    private func dataDidChange() {
        dropDeadSelection()
        reschedule()
        restartWatcherIfNeeded()
    }

    private func dropDeadSelection() {
        switch selection {
        case .thread(let id) where index.threads[id] == nil: selection = nil
        case .task(let id) where index.tasks[id] == nil: selection = nil
        case .file(let id) where data.file(id) == nil: selection = nil
        default: break
        }
        if case .project(let id) = screen, index.projects[id] == nil { screen = .today }
    }

    func show(_ text: String) { toast = Toast(text: text) }

    /// 실패할 수 있는 일을 하고, 실패하면 이유를 보여 준다.
    func attempt(_ work: () throws -> Void) {
        do { try work() } catch { errorMessage = error.localizedDescription }
    }

    // MARK: - 알림

    func reschedule() {
        notifications.schedule { [weak self] in
            guard let self else { return [] }
            let planner = NotificationPlanner(calendar: self.calendar, rules: self.preferences.notificationRules)
            let horizon = DateInterval(start: .now, duration: Double(planner.horizonDays) * 86_400)
            let external = self.visibleSystemEvents(in: horizon).map {
                ExternalEvent(id: $0.eventID, title: $0.title, start: $0.start, isAllDay: $0.isAllDay, hasOwnAlarm: $0.hasAlarm, location: $0.location)
            }
            return planner.plan(self.data, external: external, now: .now)
        }
        notifications.setBadge(myTurnThreads.count)
    }

    private func respond(to response: NotificationService.Response) {
        switch response {
        case .complete(let id): change("할 일 완료") { $0.updateTask(id) { $0.status = .done } }
        case .openThread(let id): open(.thread(id))
        case .open(let kind, let target):
            showMainWindow?()
            switch kind {
            case .task: if let target { open(.task(target)) }
            case .followUp: if let target { open(.thread(target)) }
            case .event:
                calendarDate = now
                screen = .calendar
            case .briefing: screen = .today
            }
        }
    }

    /// 항목이 있는 화면으로 옮겨 상세를 연다.
    func open(_ target: Selection) {
        showMainWindow?()
        switch target {
        case .thread(let id):
            guard index.threads[id] != nil else { return }
            if screen != .today, screen != .threads { screen = .threads }
            select(target)
        case .task(let id):
            guard index.tasks[id] != nil else { return }
            if screen != .today, screen != .tasks { screen = .tasks }
            select(target)
        case .file(let id):
            guard data.file(id) != nil else { return }
            screen = .files
            select(target)
        }
    }

    func select(_ target: Selection?) {
        selection = target
        if case .thread(let id) = target, (index.unread[id] ?? 0) > 0 { change("읽음", canUndo: false) { $0.markRead(id) } }
    }

    // MARK: - 시작과 백그라운드 일

    public func start() {
        notifications.onResponse = { [weak self] in self?.respond(to: $0) }
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                // 분이 바뀌는 순간에 맞춰 깨어난다.
                let wait = 60 - Date.now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
                try? await Task.sleep(for: .seconds(wait + 0.05))
                guard let self else { return }
                let isNewDay = !self.calendar.isDate(self.now, inSameDayAs: .now)
                self.now = .now
                if isNewDay {
                    self.reschedule()
                    self.backUpDaily()
                }
            }
        }
        applyHotKey()
        backUpDaily()
        refreshFiles()
        restartWatcherIfNeeded()
        Task {
            await notifications.refreshAccess()
            reschedule()
            await connectSlack()
        }
    }

    func retrySlack() { Task { if slack.isConnected { await syncSlack() } else { await connectSlack() } } }

    private func connectSlack() async {
        await slack.restore()
        await syncSlack()
        restartSlackTimer()
    }

    /// 다른 앱에 다녀온 사이 바뀐 권한과 시각을 맞춘다.
    public func didBecomeActive() {
        now = .now
        calendars.refreshAccess()
        Task {
            let before = notifications.access
            await notifications.refreshAccess()
            if before != notifications.access { reschedule() }
            // 켤 때 인터넷이 끊겨 있었다면 돌아왔을 때 다시 연결한다.
            if !slack.isConnected, case .failed = slack.status { await connectSlack() }
        }
    }

    func applyHotKey() {
        hotKey?.stop()
        hotKey = nil
        guard preferences.isHotKeyOn, openQuickPanel != nil else { return }
        hotKey = HotKey { [weak self] in self?.openQuickPanel?() }
        if hotKey == nil { show("\(HotKey.label) 단축키는 다른 앱이 쓰고 있습니다") }
    }

    // MARK: - 슬랙

    var slackChannels: [String] { activeProjects.compactMap(\.slackChannelID) }

    func restartSlackTimer() {
        guard slack.isConnected else { return }
        slack.startTimer(minutes: preferences.slackSyncMinutes) { [weak self] in await self?.syncSlack() }
    }

    func syncSlack() async {
        guard slack.isConnected else { return }
        let since = calendar.date(byAdding: .day, value: -preferences.slackLookbackDays, to: .now) ?? .now
        await slack.sync(channels: slackChannels, since: since, data: { self.data }) { snapshot, me in
            let isFirst = !self.data.cursors.contains { $0.id == snapshot.channelID }
            var turns: [RecordID] = []
            self.change("슬랙 동기화", canUndo: false) { turns = SlackMerge.apply(snapshot, me: me, to: &$0, now: .now) }
            // 처음 가져올 때는 지난 글까지 한꺼번에 알리지 않는다.
            if !isFirst, self.preferences.notifiesTurns { self.announce(turns) }
        }
    }

    private func announce(_ turns: [RecordID]) {
        for id in turns.prefix(3) {
            guard let thread = index.threads[id] else { continue }
            let last = index.comments[.thread(id)]?.last { !$0.isMine }
            notifications.announceTurn(
                threadID: id, title: thread.title, body: last.map { "\($0.authorName): \(SlackText.plain($0.body).prefix(120))" } ?? "")
        }
        if turns.count > 3 {
            notifications.announceTurn(threadID: turns[3], title: "내 차례 스레드 \(turns.count - 3)개 더", body: "가닥에서 모두 확인해 주세요.")
        }
    }

    func sendReply(_ text: String, to thread: ThreadItem) async throws {
        guard let channel = thread.slackChannelID, let ts = thread.slackTS else { return }
        let sent = try await slack.reply(channel: channel, thread: ts, text: text)
        let name = slack.identity.flatMap { me in data.people.first { $0.id == me.userId }?.name } ?? preferences.myName
        change("슬랙 답글", canUndo: false) { data in
            data.comments.append(Comment(subject: .thread(thread.id), origin: .slack, authorName: name, isMine: true, body: text, slackTS: sent.ts, createdAt: sent.sentAt))
            data.updateThread(thread.id) {
                $0.lastActivityAt = max($0.lastActivityAt, sent.sentAt)
                $0.replyCount += 1
            }
            data.markRead(thread.id)
        }
    }

    // MARK: - 파일

    @discardableResult
    func addFiles(_ urls: [URL], projectID: RecordID?, to subject: Subject? = nil) -> Int {
        let found = urls.compactMap { FileScanner.describe($0.path) }
        guard !found.isEmpty else { return 0 }
        change(found.count == 1 ? "파일 추가" : "파일 \(found.count)개 추가") { data in
            for item in found {
                let id: RecordID
                if let existing = data.files.first(where: { $0.path == item.path }) {
                    id = existing.id
                    if let projectID, existing.projectID == nil { data.updateFile(id) { $0.projectID = projectID } }
                } else {
                    let file = FileItem(
                        projectID: projectID, name: item.name, path: item.path, bookmark: FileScanner.bookmark(item.path), sizeBytes: item.size,
                        modifiedAt: item.modifiedAt)
                    data.files.append(file)
                    id = file.id
                }
                data.restore(path: item.path)
                if let subject { data.link(file: id, to: subject) }
            }
        }
        return found.count
    }

    func addFolder(_ url: URL, projectID: RecordID?, importsAll: Bool) {
        guard !data.folders.contains(where: { $0.path == url.path }) else {
            show("이미 연결한 폴더입니다")
            return
        }
        change("폴더 연결") {
            $0.folders.append(WatchedFolder(projectID: projectID, path: url.path, bookmark: FileScanner.bookmark(url.path), importsAll: importsAll))
        }
        refreshFiles()
    }

    /// 연결한 폴더를 다시 훑고, 옮긴 파일을 찾아간다. 디스크 읽기는 화면을 막지 않게 뒤에서 한다.
    func refreshFiles() {
        guard !isScanning else { return }
        let folders = data.folders
        let known = data.files.compactMap { file in file.path.map { ($0, file.bookmark) } }
        guard !folders.isEmpty || !known.isEmpty else { return }
        isScanning = true
        Task {
            let (scans, missing, moved, bookmarks) = await Task.detached(priority: .utility) {
                let scans = folders.map { ($0, FileScanner.scan($0.path)) }
                let missing = Set(known.map(\.0).filter { !FileManager.default.fileExists(atPath: $0) })
                var moved: [Data: String] = [:]
                for (path, bookmark) in known where missing.contains(path) {
                    if let bookmark { moved[bookmark] = FileScanner.resolve(bookmark) }
                }
                let knownPaths = Set(known.map(\.0))
                var bookmarks: [String: Data] = [:]
                for (folder, scan) in scans where folder.importsAll {
                    for file in scan.files where !knownPaths.contains(file.path) { bookmarks[file.path] = FileScanner.bookmark(file.path) }
                }
                return (scans, missing, moved, bookmarks)
            }.value
            isScanning = false
            change("파일 새로 고침", canUndo: false) { data in
                data.refreshFilePaths(exists: { !missing.contains($0) }, resolve: { moved[$0] })
                for (folder, scan) in scans {
                    data.absorb(scan, from: folder, now: .now) { bookmarks[$0] ?? FileScanner.bookmark($0) }
                }
            }
            folderNotices = [:]
            for (folder, scan) in scans {
                if scan.isUnreadable { folderNotices[folder.id] = "폴더를 읽을 수 없습니다. 폴더가 있는지, 접근 권한이 있는지 확인해 주세요." }
                if scan.isTruncated { folderNotices[folder.id] = "파일이 많아 \(FileScanner.limit)개까지만 읽었습니다. 더 안쪽 폴더를 연결해 주세요." }
            }
        }
    }

    private func restartWatcherIfNeeded() {
        let paths = data.folders.map(\.path).sorted()
        guard paths != watchedPaths, supportFolder != nil else { return }
        watcher?.stop()
        watchedPaths = paths
        watcher = paths.isEmpty ? nil : FolderWatcher(paths: paths) { [weak self] in self?.refreshFiles() }
    }

    // MARK: - 백업

    private static let backupsToKeep = 14

    var backupFolder: URL? { supportFolder?.appending(path: "Backups") }

    /// 하루에 한 번 사본을 남기고 오래된 것은 정리한다.
    private func backUpDaily() {
        guard let folder = backupFolder else { return }
        let parts = calendar.dateComponents([.year, .month, .day], from: .now)
        let name = String(format: "gadak-%04d%02d%02d.sqlite", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let path = folder.appending(path: name).path
        guard !FileManager.default.fileExists(atPath: path) else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try storage.backup(to: path)
            let old = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                .filter { $0.hasPrefix("gadak-") && $0.hasSuffix(".sqlite") }.sorted().dropLast(Self.backupsToKeep)
            for name in old { try FileManager.default.removeItem(at: folder.appending(path: name)) }
        } catch {
            errorMessage = "오늘 백업을 만들지 못했습니다. \(error.localizedDescription)"
        }
    }

    func importBundle(from url: URL) {
        attempt {
            let bundle = try DataBundle.decode(Data(contentsOf: url))
            let before = (data.threads.count, data.tasks.count)
            change("가져오기") { $0.merge(bundle) }
            show("가져왔습니다. 스레드 \(data.threads.count - before.0)개, 할 일 \(data.tasks.count - before.1)개가 늘었습니다")
        }
    }

    func exportBundle(to url: URL) {
        attempt {
            try DataBundle(data).encoded().write(to: url, options: .atomic)
            show("내보냈습니다")
        }
    }
}
