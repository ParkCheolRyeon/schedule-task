import Foundation

/// 내보내기와 가져오기에 쓰는 파일 형식(.gadak.json).
/// 백업 전체를 담을 수도 있고, 일부만 담아 기존 데이터에 합칠 수도 있다.
public struct DataBundle: Codable, Sendable {
    public static let formatName = "gadak.bundle"
    public static let currentVersion = 1

    public var format: String
    public var version: Int
    public var exportedAt: Date
    public var projects: [Project]
    public var threads: [ThreadItem]
    public var tasks: [TaskItem]
    public var checklist: [ChecklistItem]
    public var events: [EventItem]
    public var comments: [Comment]
    public var files: [FileItem]
    public var fileLinks: [FileLink]
    public var folders: [WatchedFolder]
    public var people: [Person]

    public init(_ data: Dataset, exportedAt: Date = .now) {
        format = Self.formatName
        version = Self.currentVersion
        self.exportedAt = exportedAt
        projects = data.projects
        threads = data.threads
        tasks = data.tasks
        checklist = data.checklist
        events = data.events
        comments = data.comments
        files = data.files
        fileLinks = data.fileLinks
        folders = data.folders
        people = data.people
    }

    public enum Failure: LocalizedError, Equatable {
        case notABundle
        case newerVersion(Int)

        public var errorDescription: String? {
            switch self {
            case .notABundle: "가닥에서 내보낸 파일이 아닙니다."
            case .newerVersion(let version): "더 새로운 버전(\(version))의 가닥에서 만든 파일입니다. 앱을 업데이트한 뒤 다시 가져와 주세요."
            }
        }
    }

    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .deferredToDate
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> DataBundle {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        guard let header = try? decoder.decode(Header.self, from: data), header.format == formatName else { throw Failure.notABundle }
        guard header.version <= currentVersion else { throw Failure.newerVersion(header.version) }
        return try decoder.decode(DataBundle.self, from: data)
    }
}

extension Dataset {
    /// 묶음을 합친다. 같은 항목(ID, 슬랙 채널, 슬랙 글, 경로)은 새 값으로 바꾸고 나머지는 더한다.
    public mutating func merge(_ bundle: DataBundle) {
        var projectIDs: [RecordID: RecordID] = [:]
        for incoming in bundle.projects {
            let match = projects.firstIndex {
                $0.id == incoming.id || ($0.slackChannelID != nil && $0.slackChannelID == incoming.slackChannelID)
            }
            var project = incoming
            if let match {
                project.id = projects[match].id
                projects[match] = project
            } else {
                projects.append(project)
            }
            projectIDs[incoming.id] = project.id
        }
        func mappedProject(_ id: RecordID?) -> RecordID? { id.flatMap { projectIDs[$0] ?? (project($0) == nil ? nil : $0) } }

        var threadIDs: [RecordID: RecordID] = [:]
        for incoming in bundle.threads {
            let match = threads.firstIndex {
                $0.id == incoming.id
                    || ($0.slackTS != nil && $0.slackTS == incoming.slackTS && $0.slackChannelID == incoming.slackChannelID)
            }
            var thread = incoming
            thread.projectID = mappedProject(incoming.projectID)
            if let match {
                thread.id = threads[match].id
                threads[match] = thread
            } else {
                threads.append(thread)
            }
            threadIDs[incoming.id] = thread.id
        }
        func mappedThread(_ id: RecordID?) -> RecordID? { id.flatMap { threadIDs[$0] ?? (thread($0) == nil ? nil : $0) } }

        for var task in bundle.tasks {
            task.projectID = mappedProject(task.projectID)
            task.threadID = mappedThread(task.threadID)
            Self.upsert(&tasks, task)
        }
        for var event in bundle.events {
            event.projectID = mappedProject(event.projectID)
            event.threadID = mappedThread(event.threadID)
            Self.upsert(&events, event)
        }

        var fileIDs: [RecordID: RecordID] = [:]
        for incoming in bundle.files {
            let match = files.firstIndex {
                $0.id == incoming.id || ($0.path != nil && $0.path == incoming.path)
                    || ($0.slackFileID != nil && $0.slackFileID == incoming.slackFileID)
            }
            var file = incoming
            file.projectID = mappedProject(incoming.projectID)
            if let match {
                file.id = files[match].id
                files[match] = file
            } else {
                files.append(file)
            }
            fileIDs[incoming.id] = file.id
        }

        let taskIDs = Set(tasks.map(\.id))
        let eventIDs = Set(events.map(\.id))
        for item in bundle.checklist where taskIDs.contains(item.taskID) { Self.upsert(&checklist, item) }
        for var comment in bundle.comments {
            comment.threadID = mappedThread(comment.threadID)
            if let id = comment.taskID, !taskIDs.contains(id) { continue }
            if let id = comment.eventID, !eventIDs.contains(id) { continue }
            guard comment.subject != nil else { continue }
            if let ts = comment.slackTS,
                let match = comments.firstIndex(where: { $0.threadID == comment.threadID && $0.slackTS == ts }) {
                comment.id = comments[match].id
                comments[match] = comment
            } else {
                Self.upsert(&comments, comment)
            }
        }
        for incoming in bundle.fileLinks {
            guard let fileID = fileIDs[incoming.fileID] else { continue }
            if let id = mappedThread(incoming.threadID) {
                link(file: fileID, to: .thread(id))
            } else if let id = incoming.taskID, taskIDs.contains(id) {
                link(file: fileID, to: .task(id))
            } else if let id = incoming.eventID, eventIDs.contains(id) {
                link(file: fileID, to: .event(id))
            }
        }
        for var folder in bundle.folders where !folders.contains(where: { $0.path == folder.path }) {
            folder.projectID = mappedProject(folder.projectID)
            Self.upsert(&folders, folder)
        }
        for person in bundle.people { Self.upsert(&people, person) }
    }

    private static func upsert<T: Identifiable>(_ list: inout [T], _ item: T) {
        if let index = list.firstIndex(where: { $0.id == item.id }) {
            list[index] = item
        } else {
            list.append(item)
        }
    }
}
