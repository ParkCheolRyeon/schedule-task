import Foundation
import Testing
@testable import GadakCore

@Suite struct StorageTests {
    @Test func 저장하고_다시_읽어도_똑같다() throws {
        let storage = try Storage()
        var data = Fixture.dataset()
        // 소수점 아래가 긴 시각도 그대로 돌아와야 한다.
        data.tasks[0].createdAt = Date(timeIntervalSinceReferenceDate: 819_000_000.123456789)
        data.tasks[0].dueHistory = [DueChange(from: .now, to: nil, at: .now, reason: "자료 지연")]
        try storage.save(from: Dataset(), to: data)
        #expect(try storage.load().normalized == data.normalized)
    }

    /// 메모리에서 지운 결과와 외래 키 규칙이 지운 결과가 항상 같아야 한다.
    @Test(arguments: ["project", "thread", "task", "event", "file"])
    func 지운_결과가_저장소와_일치한다(kind: String) throws {
        let storage = try Storage()
        let before = Fixture.dataset()
        try storage.save(from: Dataset(), to: before)
        var after = before
        switch kind {
        case "project": after.deleteProject(before.projects[0].id)
        case "thread": after.deleteThread(before.threads[0].id)
        case "task": after.deleteTask(before.tasks[0].id)
        case "event": after.deleteEvent(before.events[0].id)
        default: after.deleteFile(before.files[0].id)
        }
        try storage.save(from: before, to: after)
        #expect(try storage.load().normalized == after.normalized)

        // 실행 취소: 반대로 저장하면 처음으로 돌아온다.
        try storage.save(from: after, to: before)
        #expect(try storage.load().normalized == before.normalized)
    }

    @Test func 저장에_실패하면_아무것도_바뀌지_않는다() throws {
        let storage = try Storage()
        let before = Fixture.dataset()
        try storage.save(from: Dataset(), to: before)
        var broken = before
        broken.projects[0].name = "바뀌면 안 됨"
        broken.tasks[0].threadID = "없는 스레드"
        #expect(throws: (any Error).self) { try storage.save(from: before, to: broken) }
        #expect(try storage.load().normalized == before.normalized)
    }

    @Test func 파일로_저장하고_백업한다() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appending(path: "gadak.sqlite").path
        let data = Fixture.dataset()
        try Storage(path: path).save(from: Dataset(), to: data)
        let reopened = try Storage(path: path)
        #expect(try reopened.load().normalized == data.normalized)
        let copy = folder.appending(path: "backup.sqlite").path
        try reopened.backup(to: copy)
        #expect(try Storage(path: copy).load().normalized == data.normalized)
    }
}

@Suite struct DatasetTests {
    @Test func 마감을_바꾸면_이력이_남는다() {
        var data = Fixture.dataset()
        let id = data.tasks[0].id
        let first = data.tasks[0].dueAt
        data.updateTask(id, now: Fixture.now, reason: "외주 지연") { $0.dueAt = Fixture.date(2027, 1, 6) }
        #expect(data.tasks[0].dueHistory == [DueChange(from: first, to: Fixture.date(2027, 1, 6), at: Fixture.now, reason: "외주 지연")])
        data.updateTask(id) { $0.title = "이름만 바꿈" }
        #expect(data.tasks[0].dueHistory.count == 1)
        data.updateTask(id) { $0.dueAt = nil }
        #expect(data.tasks[0].dueHasTime == false)
    }

    @Test func 완료_시각은_완료할_때만_남는다() {
        var data = Fixture.dataset()
        let id = data.tasks[0].id
        data.updateTask(id, now: Fixture.now) { $0.status = .done }
        #expect(data.tasks[0].completedAt == Fixture.now)
        data.updateTask(id) { $0.status = .todo }
        #expect(data.tasks[0].completedAt == nil)
    }

    @Test func 스레드를_넘기면_멘션이_정리된다() {
        var data = Fixture.dataset()
        let id = data.threads[0].id
        #expect(data.comments[0].needsMe)
        #expect(data.unreadCount(of: data.threads[0]) == 1)
        data.passThread(id, to: .waiting, waitingOn: "김하나", now: Fixture.now)
        #expect(data.threads[0].state == .waiting)
        #expect(data.threads[0].waitingOn == "김하나")
        #expect(!data.comments[0].needsMe)
        #expect(data.unreadCount(of: data.threads[0]) == 0)
        data.passThread(id, to: .done, now: Fixture.now)
        #expect(data.threads[0].waitingOn == nil)
        #expect(data.threads[0].followUpOn == nil)
    }

    @Test func 반복_일정의_한_회차만_옮긴다() throws {
        var data = Fixture.dataset()
        let id = data.events[0].id
        let occurrence = Fixture.date(2026, 12, 28, 10)
        data.moveEvent(id, occurrence: occurrence, to: Fixture.date(2026, 12, 29, 14), end: Fixture.date(2026, 12, 29, 15), scope: .thisOne)
        #expect(data.events.count == 2)
        #expect(data.events[0].exceptions == [occurrence])
        #expect(data.events[1].recurrence == nil)
        #expect(data.events[1].startAt == Fixture.date(2026, 12, 29, 14))

        data.moveEvent(id, occurrence: Fixture.date(2027, 1, 4, 10), to: Fixture.date(2027, 1, 5, 11), end: Fixture.date(2027, 1, 5, 11, 30), scope: .all)
        #expect(data.events[0].startAt == Fixture.date(2026, 12, 22, 11))
        #expect(data.events[0].endAt == Fixture.date(2026, 12, 22, 11, 30))
    }

    @Test func 묶음을_내보내고_다시_합쳐도_늘어나지_않는다() throws {
        let data = Fixture.dataset()
        let bundle = try DataBundle.decode(DataBundle(data).encoded())
        var empty = Dataset()
        empty.merge(bundle)
        var expected = data
        expected.cursors = []
        #expect(empty.comments.count == 3 && empty.fileLinks.count == 3)
        #expect(empty.normalized.tasks == expected.normalized.tasks)
        #expect(empty.normalized.comments == expected.normalized.comments)
        let once = empty
        empty.merge(bundle)
        #expect(empty == once)
    }

    @Test func 다른_ID로_온_같은_슬랙_글은_합쳐진다() throws {
        var data = Fixture.dataset()
        var other = Fixture.dataset()
        other.projects[0].name = "새 이름"
        data.merge(DataBundle(other))
        #expect(data.projects.count == 1 && data.projects[0].name == "새 이름")
        #expect(data.threads.count == 1)
        #expect(data.tasks.count == 2)
        #expect(data.tasks.allSatisfy { $0.projectID == data.projects[0].id && $0.threadID == data.threads[0].id })
        // 합친 결과도 저장소 규칙을 지켜야 한다.
        let storage = try Storage()
        try storage.save(from: Dataset(), to: data)
        #expect(try storage.load().normalized == data.normalized)
    }

    @Test func 되돌려도_그_뒤에_생긴_변경은_남는다() {
        let before = Fixture.dataset()
        var after = before
        after.deleteThread(before.threads[0].id)
        after.tasks[0].title = "바꾼 제목"
        var current = after
        current.tasks.append(TaskItem(title: "나중에 추가"))
        current.comments.append(Comment(subject: .task(before.tasks[0].id), body: "나중 메모"))
        current.revert(from: after, to: before)
        #expect(current.threads == before.threads)
        #expect(current.tasks.map(\.title) == ["시안 검토", "나중에 추가"])
        #expect(current.comments.count == before.comments.count + 1)
        #expect(current.fileLinks.count == before.fileLinks.count)
    }

    @Test func 가닥_파일이_아니면_거절한다() {
        #expect(throws: DataBundle.Failure.notABundle) { try DataBundle.decode(Data("{}".utf8)) }
        #expect(throws: DataBundle.Failure.newerVersion(99)) { try DataBundle.decode(Data(#"{"format":"gadak.bundle","version":99}"#.utf8)) }
    }
}
