import Foundation
import GRDB

/// 데이터 한 종류가 SQLite 표 하나에 대응한다.
protocol Record: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable, Sendable where ID == RecordID {}

extension Record {
    // 저장했다가 다시 읽어도 메모리 값과 한 비트도 다르지 않게 Double 그대로 넣는다.
    public static func databaseDateEncodingStrategy(for column: String) -> DatabaseDateEncodingStrategy { .timeIntervalSinceReferenceDate }
    public static func databaseDateDecodingStrategy(for column: String) -> DatabaseDateDecodingStrategy { .timeIntervalSinceReferenceDate }

    public static func databaseJSONEncoder(for column: String) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .deferredToDate
        return encoder
    }

    public static func databaseJSONDecoder(for column: String) -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        return decoder
    }
}

extension Project: Record { public static let databaseTableName = "project" }
extension ThreadItem: Record { public static let databaseTableName = "thread" }
extension TaskItem: Record { public static let databaseTableName = "task" }
extension ChecklistItem: Record { public static let databaseTableName = "checklistItem" }
extension EventItem: Record { public static let databaseTableName = "event" }
extension Comment: Record { public static let databaseTableName = "comment" }
extension FileItem: Record { public static let databaseTableName = "file" }
extension FileLink: Record { public static let databaseTableName = "fileLink" }
extension WatchedFolder: Record { public static let databaseTableName = "watchedFolder" }
extension Person: Record { public static let databaseTableName = "person" }
extension SlackCursor: Record { public static let databaseTableName = "slackCursor" }
extension Dismissal: Record { public static let databaseTableName = "dismissal" }

/// SQLite 저장소. 화면은 `Dataset`만 보고, 여기서는 두 상태의 차이를 한 트랜잭션으로 기록한다.
public final class Storage: Sendable {
    private let queue: DatabaseQueue

    /// path가 nil이면 메모리에만 둔다(테스트, 미리보기).
    public init(path: String? = nil) throws {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        if let path {
            try FileManager.default.createDirectory(
                at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
            queue = try DatabaseQueue(path: path, configuration: configuration)
        } else {
            queue = try DatabaseQueue(configuration: configuration)
        }
        try Self.migrator.migrate(queue)
    }

    public func load() throws -> Dataset {
        try queue.read { db in
            var data = Dataset()
            data.projects = try Project.order(Column("sortOrder"), Column("createdAt")).fetchAll(db)
            data.threads = try ThreadItem.order(Column("lastActivityAt").desc).fetchAll(db)
            data.tasks = try TaskItem.order(Column("createdAt")).fetchAll(db)
            data.checklist = try ChecklistItem.order(Column("sortOrder")).fetchAll(db)
            data.events = try EventItem.order(Column("startAt")).fetchAll(db)
            data.comments = try Comment.order(Column("createdAt")).fetchAll(db)
            data.files = try FileItem.order(Column("modifiedAt").desc).fetchAll(db)
            data.fileLinks = try FileLink.fetchAll(db)
            data.folders = try WatchedFolder.order(Column("addedAt")).fetchAll(db)
            data.people = try Person.fetchAll(db)
            data.cursors = try SlackCursor.fetchAll(db)
            data.dismissals = try Dismissal.fetchAll(db)
            return data
        }
    }

    /// old에서 new로 바뀐 행만 쓴다. 하나라도 실패하면 아무것도 쓰지 않는다.
    public func save(from old: Dataset, to new: Dataset) throws {
        try queue.write { db in
            // 표를 쓰는 순서와 상관없이 외래 키는 트랜잭션 끝에서 한 번만 검사한다.
            try db.execute(sql: "PRAGMA defer_foreign_keys = ON")
            try Self.write(old.projects, new.projects, db)
            try Self.write(old.threads, new.threads, db)
            try Self.write(old.tasks, new.tasks, db)
            try Self.write(old.checklist, new.checklist, db)
            try Self.write(old.events, new.events, db)
            try Self.write(old.files, new.files, db)
            try Self.write(old.comments, new.comments, db)
            try Self.write(old.fileLinks, new.fileLinks, db)
            try Self.write(old.folders, new.folders, db)
            try Self.write(old.people, new.people, db)
            try Self.write(old.cursors, new.cursors, db)
            try Self.write(old.dismissals, new.dismissals, db)
        }
    }

    /// 열려 있는 상태 그대로 안전하게 사본을 만든다.
    public func backup(to path: String) throws {
        let destination = try DatabaseQueue(path: path)
        try queue.backup(to: destination)
        try destination.close()
    }

    private static func write<T: Record>(_ old: [T], _ new: [T], _ db: Database) throws {
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        var removed = Set(before.keys)
        for record in new {
            removed.remove(record.id)
            if let previous = before[record.id] {
                if previous != record { try record.update(db) }
            } else {
                try record.insert(db)
            }
        }
        // 부모를 지울 때 자식이 이미 연쇄 삭제됐을 수 있으므로 없는 행은 그냥 지나간다.
        for id in removed { _ = try T.deleteOne(db, key: id) }
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "project") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("dye", .text).notNull()
                t.column("slackChannelID", .text).unique()
                t.column("sortOrder", .integer).notNull()
                t.column("isArchived", .boolean).notNull()
                t.column("createdAt", .double).notNull()
            }
            try db.create(table: "thread") { t in
                t.primaryKey("id", .text)
                t.column("projectID", .text).indexed().references("project", onDelete: .setNull)
                t.column("title", .text).notNull()
                t.column("summary", .text).notNull()
                t.column("codes", .text).notNull()
                t.column("authorName", .text).notNull()
                t.column("state", .text).notNull().check { ["myTurn", "waiting", "watching", "done"].contains($0) }
                t.column("settledAt", .double).notNull()
                t.column("waitingOn", .text)
                t.column("nextAction", .text)
                t.column("followUpOn", .double)
                t.column("lastActivityAt", .double).notNull()
                t.column("lastReadAt", .double)
                t.column("replyCount", .integer).notNull()
                t.column("isImportant", .boolean).notNull()
                t.column("permalink", .text)
                t.column("slackChannelID", .text)
                t.column("slackTS", .text)
                t.column("createdAt", .double).notNull()
                t.uniqueKey(["slackChannelID", "slackTS"])
            }
            try db.create(table: "task") { t in
                t.primaryKey("id", .text)
                t.column("projectID", .text).indexed().references("project", onDelete: .setNull)
                t.column("threadID", .text).indexed().references("thread", onDelete: .setNull)
                t.column("title", .text).notNull()
                t.column("notes", .text).notNull()
                t.column("codes", .text).notNull()
                t.column("status", .text).notNull().check { ["todo", "doing", "waiting", "done"].contains($0) }
                t.column("priority", .integer).notNull().check { (0...3).contains($0) }
                t.column("isImportant", .boolean).notNull()
                t.column("ownerName", .text).notNull()
                t.column("isMine", .boolean).notNull()
                t.column("dueAt", .double)
                t.column("dueHasTime", .boolean).notNull()
                t.column("plannedStartAt", .double)
                t.column("plannedMinutes", .integer).notNull().check { $0 > 0 }
                t.column("remindBefore", .text).notNull()
                t.column("dueHistory", .text).notNull()
                t.column("completedAt", .double)
                t.column("sortOrder", .double).notNull()
                t.column("createdAt", .double).notNull()
            }
            try db.create(table: "checklistItem") { t in
                t.primaryKey("id", .text)
                t.column("taskID", .text).notNull().indexed().references("task", onDelete: .cascade)
                t.column("title", .text).notNull()
                t.column("isDone", .boolean).notNull()
                t.column("sortOrder", .double).notNull()
            }
            try db.create(table: "event") { t in
                t.primaryKey("id", .text)
                t.column("projectID", .text).indexed().references("project", onDelete: .setNull)
                t.column("threadID", .text).indexed().references("thread", onDelete: .setNull)
                t.column("title", .text).notNull()
                t.column("startAt", .double).notNull()
                t.column("endAt", .double).notNull()
                t.column("isAllDay", .boolean).notNull()
                t.column("location", .text).notNull()
                t.column("notes", .text).notNull()
                t.column("recurrence", .text)
                t.column("exceptions", .text).notNull()
                t.column("remindBefore", .text).notNull()
                t.column("createdAt", .double).notNull()
                t.check(sql: "endAt >= startAt")
            }
            try db.create(table: "file") { t in
                t.primaryKey("id", .text)
                t.column("projectID", .text).indexed().references("project", onDelete: .setNull)
                t.column("name", .text).notNull()
                t.column("path", .text).unique()
                t.column("bookmark", .blob)
                t.column("slackFileID", .text).unique()
                t.column("sizeBytes", .integer)
                t.column("modifiedAt", .double).notNull()
                t.column("sharedBy", .text)
                t.column("isPinned", .boolean).notNull()
                t.column("isMissing", .boolean).notNull()
                t.column("addedAt", .double).notNull()
            }
            let hasOneSubject = "(threadID IS NOT NULL) + (taskID IS NOT NULL) + (eventID IS NOT NULL) = 1"
            try db.create(table: "comment") { t in
                t.primaryKey("id", .text)
                t.column("threadID", .text).indexed().references("thread", onDelete: .cascade)
                t.column("taskID", .text).indexed().references("task", onDelete: .cascade)
                t.column("eventID", .text).indexed().references("event", onDelete: .cascade)
                t.column("origin", .text).notNull().check { ["slack", "memo"].contains($0) }
                t.column("authorName", .text).notNull()
                t.column("isMine", .boolean).notNull()
                t.column("mentionsMe", .boolean).notNull()
                t.column("body", .text).notNull()
                t.column("slackTS", .text)
                t.column("resolvedAt", .double)
                t.column("createdAt", .double).notNull()
                t.uniqueKey(["threadID", "slackTS"])
                t.check(sql: hasOneSubject)
            }
            try db.create(table: "fileLink") { t in
                t.primaryKey("id", .text)
                t.column("fileID", .text).notNull().indexed().references("file", onDelete: .cascade)
                t.column("threadID", .text).indexed().references("thread", onDelete: .cascade)
                t.column("taskID", .text).indexed().references("task", onDelete: .cascade)
                t.column("eventID", .text).indexed().references("event", onDelete: .cascade)
                t.check(sql: hasOneSubject)
            }
            try db.create(table: "watchedFolder") { t in
                t.primaryKey("id", .text)
                t.column("projectID", .text).references("project", onDelete: .setNull)
                t.column("path", .text).notNull().unique()
                t.column("bookmark", .blob)
                t.column("importsAll", .boolean).notNull()
                t.column("addedAt", .double).notNull()
            }
            try db.create(table: "person") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
            }
            try db.create(table: "slackCursor") { t in
                t.primaryKey("id", .text)
                t.column("latestTS", .text).notNull()
                t.column("syncedAt", .double).notNull()
            }
            try db.create(table: "dismissal") { t in
                t.primaryKey("id", .text)
                t.column("dismissedAt", .double).notNull()
            }
        }
        return migrator
    }
}
