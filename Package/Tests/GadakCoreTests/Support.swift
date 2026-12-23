import Foundation
import Testing
@testable import GadakCore

/// 모든 테스트는 2026년 12월 23일 수요일 18시(서울)를 "지금"으로 본다.
enum Fixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        calendar.locale = Locale(identifier: "ko_KR")
        calendar.firstWeekday = 2
        return calendar
    }()

    static let now = date(2026, 12, 23, 18)

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// 표마다 관계가 하나씩은 있는 작은 데이터.
    static func dataset() -> Dataset {
        var data = Dataset()
        let project = Project(name: "앱 개편", dye: .jjok, slackChannelID: "C1", createdAt: now)
        let thread = ThreadItem(
            projectID: project.id, title: "시안 확정", codes: ["M-01"], state: .myTurn, followUpOn: date(2026, 12, 24),
            lastActivityAt: now, slackChannelID: "C1", slackTS: "1.1", createdAt: now)
        let task = TaskItem(
            projectID: project.id, threadID: thread.id, title: "시안 검토", codes: ["M-01", "Q-02"], dueAt: date(2026, 12, 24, 15), dueHasTime: true,
            remindBefore: [10, 60], createdAt: now)
        let event = EventItem(
            projectID: project.id, threadID: thread.id, title: "주간회의", startAt: date(2026, 12, 21, 10), endAt: date(2026, 12, 21, 11),
            recurrence: Recurrence(frequency: .weekly, until: date(2027, 1, 31)), createdAt: now)
        let file = FileItem(projectID: project.id, name: "안내서_v1.xlsx", path: "/tmp/안내서_v1.xlsx", bookmark: Data([1, 2]), modifiedAt: now, addedAt: now)
        data.projects = [project]
        data.threads = [thread]
        data.tasks = [task]
        data.events = [event]
        data.files = [file]
        data.checklist = [ChecklistItem(taskID: task.id, title: "색 확인")]
        data.comments = [
            Comment(subject: .thread(thread.id), origin: .slack, authorName: "김하나", isMine: false, mentionsMe: true, body: "확인 부탁드려요", slackTS: "1.2", createdAt: now),
            Comment(subject: .task(task.id), body: "메모", createdAt: now),
            Comment(subject: .event(event.id), body: "회의 메모", createdAt: now),
        ]
        data.fileLinks = [
            FileLink(fileID: file.id, subject: .thread(thread.id)), FileLink(fileID: file.id, subject: .task(task.id)),
            FileLink(fileID: file.id, subject: .event(event.id)),
        ]
        data.folders = [WatchedFolder(projectID: project.id, path: "/tmp/watch", addedAt: now)]
        data.people = [Person(id: "U1", name: "김하나")]
        data.cursors = [SlackCursor(id: "C1", latestTS: "1.2", syncedAt: now)]
        data.dismissals = [Dismissal(id: "path:/tmp/old.txt", dismissedAt: now)]
        return data
    }
}

extension Dataset {
    /// 순서와 상관없이 내용만 비교하기 위한 정렬.
    var normalized: Dataset {
        var copy = self
        copy.projects.sort { $0.id < $1.id }
        copy.threads.sort { $0.id < $1.id }
        copy.tasks.sort { $0.id < $1.id }
        copy.checklist.sort { $0.id < $1.id }
        copy.events.sort { $0.id < $1.id }
        copy.comments.sort { $0.id < $1.id }
        copy.files.sort { $0.id < $1.id }
        copy.fileLinks.sort { $0.id < $1.id }
        copy.folders.sort { $0.id < $1.id }
        copy.people.sort { $0.id < $1.id }
        copy.cursors.sort { $0.id < $1.id }
        copy.dismissals.sort { $0.id < $1.id }
        return copy
    }
}
