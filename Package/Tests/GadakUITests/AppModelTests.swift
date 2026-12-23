import Foundation
import GadakCore
import Testing
@testable import GadakUI

func makeModel(_ data: Dataset = SampleData.dataset()) throws -> AppModel { try SampleData.model(data: data).model }

@Suite struct AppModelTests {
    @Test func 실행_취소는_그_변경만_되돌린다() throws {
        let model = try makeModel()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        undo.beginUndoGrouping()
        model.change("할 일 삭제") { $0.deleteTask("k2") }
        undo.endUndoGrouping()
        #expect(model.index.tasks["k2"] == nil && model.index.checklist["k2"] == nil)

        // 그사이 동기화로 들어온 글은 실행 취소에도 남아야 한다.
        model.change("슬랙 동기화", canUndo: false) { $0.comments.append(Comment(subject: .thread("t1"), origin: .slack, body: "새 답글", slackTS: "9.9")) }
        undo.undo()
        #expect(model.index.tasks["k2"] != nil && model.index.checklist["k2"]?.count == 3)
        #expect(model.data.comments.contains { $0.slackTS == "9.9" })
        undo.redo()
        #expect(model.index.tasks["k2"] == nil)
        #expect(model.data.comments.contains { $0.slackTS == "9.9" })
    }

    @Test func 저장에_실패하면_화면도_그대로다() throws {
        let model = try makeModel()
        let before = model.data
        model.change("잘못된 변경") { $0.checklist.append(ChecklistItem(taskID: "없는 할 일", title: "x")) }
        #expect(model.data == before)
        #expect(model.errorMessage != nil)
    }

    @Test func 지운_항목의_상세는_닫힌다() throws {
        let model = try makeModel()
        model.select(.task("k1"))
        model.change("삭제") { $0.deleteTask("k1") }
        #expect(model.selection == nil)
        model.screen = .project("p-app")
        model.change("삭제") { $0.deleteProject("p-app") }
        #expect(model.screen == .today)
        #expect(model.index.threads["t1"]?.projectID == nil)
    }

    @Test func 스레드를_열면_읽은_것이_된다() throws {
        let model = try makeModel()
        #expect(model.index.unread["t1"] == 2)
        model.select(.thread("t1"))
        #expect(model.index.unread["t1"] == nil)
        // 읽어도 나를 부른 글은 처리할 때까지 남는다.
        #expect(model.commentsForMe.contains { $0.threadID == "t1" })
    }

    @Test func 오늘_화면은_급한_것부터_나눈다() throws {
        let model = try makeModel()
        #expect(model.lateTasks.map(\.id) == ["k3"])
        #expect(model.todayTasks.map(\.id) == ["k1", "k2"])
        #expect(model.followUps.map(\.id) == ["t3"])
        #expect(Set(model.comingTasks.map(\.id)) == ["k4", "k5", "k6", "k7"])
        #expect(model.myTurnThreads.count == 3)
    }

    @Test func 빠른_추가로_할_일과_일정을_만든다() throws {
        let model = try makeModel()
        let parser = QuickParser(calendar: model.calendar, now: model.now, projects: model.data.projects, defaultEventMinutes: 60)
        model.add(parser.parse("금요일까지 의자 세기 #봄 !!"))
        let task = try #require(model.data.tasks.last)
        #expect(task.title == "의자 세기" && task.projectID == "p-event" && task.priority == .medium && task.isMine && !task.dueHasTime)
        model.add(parser.parse("@김하나 사진 전달 내일"))
        #expect(model.data.tasks.last?.isMine == false && model.data.tasks.last?.status == .waiting)
        let count = model.data.events.count
        model.add(parser.parse("내일 오후 3시 회의 30분"))
        #expect(model.data.events.count == count + 1 && model.data.events.last?.endAt.timeIntervalSince(model.data.events.last!.startAt) == 1800)
        model.add(parser.parse("   "))
        #expect(model.data.events.count == count + 1)
    }

    @Test func 답글을_할_일로_옮기면_날짜와_코드도_따라온다() throws {
        let model = try makeModel()
        let comment = try #require(model.commentsForMe.first { $0.threadID == "t1" })
        model.makeTask(from: comment)
        let task = try #require(model.data.tasks.last)
        #expect(task.threadID == "t1" && task.codes == ["M-04"] && task.projectID == "p-app")
        #expect(task.dueHasTime && model.clock.due(task) == "오늘 17:00")
        #expect(!model.commentsForMe.contains { $0.id == comment.id })
        #expect(model.selection == .task(task.id))
    }

    @Test func 날짜를_바꿔도_정한_시각은_남는다() throws {
        let model = try makeModel()
        let task = try #require(model.index.tasks["k1"])
        let tomorrow = try #require(model.calendar.date(byAdding: .day, value: 1, to: model.calendar.startOfDay(for: model.now)))
        model.setDue(task, day: tomorrow)
        let due = try #require(model.index.tasks["k1"]?.dueAt)
        #expect(model.calendar.component(.hour, from: due) == 17 && model.calendar.isDate(due, inSameDayAs: tomorrow))
        #expect(model.index.tasks["k1"]?.dueHistory.count == 1)
    }

    @Test func 내보낸_파일을_다시_가져와도_늘지_않는다() throws {
        let model = try makeModel()
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        model.exportBundle(to: url)
        let before = model.data
        model.importBundle(from: url)
        #expect(model.data.threads.count == before.threads.count && model.data.tasks.count == before.tasks.count && model.data.comments.count == before.comments.count)
        #expect(model.errorMessage == nil)
        try Data("{}".utf8).write(to: url)
        model.importBundle(from: url)
        #expect(model.errorMessage == "가닥에서 내보낸 파일이 아닙니다.")
    }
}

@Suite struct CalendarTests {
    func entry(_ model: AppModel, _ prefix: String) throws -> CalendarEntry {
        try #require(model.entries(in: model.dayRange(model.now)).first { $0.id.hasPrefix(prefix) })
    }

    @Test func 일정을_열었다_그대로_저장하면_아무것도_안_바뀐다() throws {
        let model = try makeModel()
        for prefix in ["event-e6", "event-e2", "event-e1"] {
            let before = model.data
            let draft = try #require(model.draft(for: try entry(model, prefix)))
            model.save(draft, scope: .all)
            #expect(model.data == before, "\(prefix)")
        }
    }

    @Test func 종일_일정은_마지막_날까지_보여_주고_저장한다() throws {
        let model = try makeModel()
        let day = model.calendar.startOfDay(for: model.now)
        var draft = model.newDraft(start: day, end: day, isAllDay: true)
        draft.title = "휴가"
        model.save(draft, scope: .all)
        let event = try #require(model.data.events.last)
        #expect(event.endAt == model.calendar.date(byAdding: .day, value: 1, to: day))
        let entry = try #require(model.entries(in: model.dayRange(day)).first { $0.title == "휴가" })
        #expect(model.draft(for: entry)?.end == day)
        #expect(!model.entries(in: model.dayRange(event.endAt)).contains { $0.title == "휴가" })
    }

    @Test func 반복_일정은_한_번만_옮길_수_있다() throws {
        let model = try makeModel()
        let entry = try entry(model, "event-e1")
        model.move(entry, to: entry.start.addingTimeInterval(3600), end: entry.end.addingTimeInterval(3600), scope: .thisOne)
        let titles = model.entries(in: model.dayRange(model.now)).filter { $0.title == entry.title }
        #expect(titles.map(\.start) == [entry.start.addingTimeInterval(3600)])
        let nextWeek = try #require(model.calendar.date(byAdding: .day, value: 7, to: model.now))
        #expect(model.entries(in: model.dayRange(nextWeek)).first { $0.title == entry.title }?.start == entry.start.addingTimeInterval(7 * 86_400))
    }

    @Test func 끌어_놓기() throws {
        let model = try makeModel()
        let friday = try #require(model.calendar.date(byAdding: .day, value: 2, to: model.calendar.startOfDay(for: model.now)))
        #expect(model.drop("task:k8", on: friday))
        #expect(model.index.tasks["k8"]?.dueAt == friday)
        let entry = try entry(model, "event-e2")
        #expect(model.drop("entry:\(entry.id)", on: friday))
        #expect(model.data.events.first { $0.id == "e2" }?.startAt == model.calendar.date(byAdding: .day, value: 2, to: entry.start))
        let flag = try entry2(model, "follow-t3")
        #expect(model.drop("entry:\(flag.id)", on: friday))
        #expect(model.index.threads["t3"]?.followUpOn == friday)
        // 읽기 전용 캘린더의 일정과 모르는 값은 받지 않는다.
        let holiday = try #require(model.entries(in: model.dayRange(friday)).first { $0.title == "성탄절" })
        #expect(!model.drop("entry:\(holiday.id)", on: model.now))
        #expect(!model.drop("task:없음", on: friday) && !model.drop("아무 글", on: friday))
    }

    private func entry2(_ model: AppModel, _ prefix: String) throws -> CalendarEntry { try entry(model, prefix) }

    @Test func 숨긴_캘린더와_마감_표시_설정을_지킨다() throws {
        let model = try makeModel()
        let range = model.dayRange(model.now)
        #expect(model.entries(in: range).contains { $0.title == "점심 약속" })
        model.preferences.hiddenCalendarIDs = ["work"]
        #expect(!model.entries(in: range).contains { $0.title == "점심 약속" })
        model.preferences.showsTasksInCalendar = false
        #expect(!model.entries(in: range).contains { $0.id.hasPrefix("due-") || $0.id.hasPrefix("plan-") || $0.id.hasPrefix("follow-") })
    }
}

@Suite struct ClockTests {
    @Test func 사람이_읽는_날짜() throws {
        let clock = KoreanClock(now: SampleData.now, calendar: .current)
        func at(_ days: Int, _ hour: Int = 0) -> Date { Calendar.current.date(byAdding: .hour, value: hour, to: Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: SampleData.now))!)! }
        #expect(clock.day(at(0)) == "오늘" && clock.day(at(1)) == "내일" && clock.day(at(-1)) == "어제")
        #expect(clock.ago(at(-6)) == "6일 전")
        #expect(clock.duration(90) == "1시간 30분")
        #expect(clock.moment(at(1, 9)) == "내일 9:00")
    }

    @Test func 다음_주_월요일은_늘_앞으로_온다() {
        for offset in 0..<14 {
            let now = Calendar.current.date(byAdding: .day, value: offset, to: SampleData.now)!
            var calendar = Calendar.current
            calendar.firstWeekday = 2
            let monday = QuickDay.choices(KoreanClock(now: now, calendar: calendar)).last!.date
            #expect(calendar.component(.weekday, from: monday) == 2)
            #expect(monday > now && monday.timeIntervalSince(now) <= 7 * 86_400)
        }
    }
}
