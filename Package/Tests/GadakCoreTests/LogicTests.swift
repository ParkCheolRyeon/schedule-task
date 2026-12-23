import Foundation
import Testing
@testable import GadakCore

@Suite struct RecurrenceTests {
    func starts(_ event: EventItem, _ from: Date, _ to: Date) -> [Date] {
        event.occurrences(in: DateInterval(start: from, end: to), calendar: Fixture.calendar).map(\.start)
    }

    func event(_ start: Date, hours: Double = 1, _ frequency: Recurrence.Frequency?, until: Date? = nil) -> EventItem {
        EventItem(title: "x", startAt: start, endAt: start.addingTimeInterval(hours * 3600), recurrence: frequency.map { Recurrence(frequency: $0, until: until) })
    }

    @Test func 한_번뿐인_일정() {
        let one = event(Fixture.date(2026, 12, 23, 10), nil)
        #expect(starts(one, Fixture.date(2026, 12, 23), Fixture.date(2026, 12, 24)).count == 1)
        #expect(starts(one, Fixture.date(2026, 12, 23, 11), Fixture.date(2026, 12, 24)).isEmpty)
        #expect(starts(one, Fixture.date(2026, 12, 23, 10, 30), Fixture.date(2026, 12, 24)).count == 1)
    }

    @Test func 매주와_종료일() {
        let weekly = event(Fixture.date(2026, 12, 7, 10), .weekly, until: Fixture.date(2026, 12, 21))
        #expect(starts(weekly, Fixture.date(2026, 12, 1), Fixture.date(2027, 2, 1)) == [7, 14, 21].map { Fixture.date(2026, 12, $0, 10) })
    }

    @Test func 평일마다는_주말을_건너뛴다() {
        let daily = event(Fixture.date(2026, 12, 21, 9), .weekdays)
        let days = starts(daily, Fixture.date(2026, 12, 24), Fixture.date(2026, 12, 30)).map { Fixture.calendar.component(.day, from: $0) }
        #expect(days == [24, 25, 28, 29])
    }

    @Test func 없는_날짜는_건너뛴다() {
        let monthly = event(Fixture.date(2026, 10, 31, 9), .monthly)
        let months = starts(monthly, Fixture.date(2026, 10, 1), Fixture.date(2027, 4, 1)).map { Fixture.calendar.component(.month, from: $0) }
        #expect(months == [10, 12, 1, 3])
        let leap = event(Fixture.date(2028, 2, 29, 9), .yearly)
        #expect(starts(leap, Fixture.date(2028, 1, 1), Fixture.date(2033, 1, 1)).count == 2)
    }

    @Test func 오래된_반복도_빠르고_정확하다() {
        for frequency in Recurrence.Frequency.allCases {
            let old = event(Fixture.date(2006, 3, 6, 9), frequency)
            let near = starts(old, Fixture.date(2026, 1, 1), Fixture.date(2027, 1, 1))
            let all = starts(old, Fixture.date(2006, 1, 1), Fixture.date(2027, 1, 1)).filter { $0 >= Fixture.date(2026, 1, 1) }
            #expect(near == all, "\(frequency)")
            #expect(!near.isEmpty)
        }
    }

    @Test func 뺀_회차는_나오지_않는다() {
        var weekly = event(Fixture.date(2026, 12, 7, 10), .weekly)
        weekly.exceptions = [Fixture.date(2026, 12, 14, 10)]
        #expect(starts(weekly, Fixture.date(2026, 12, 1), Fixture.date(2026, 12, 22)).count == 2)
    }
}

@Suite struct CalendarLayoutTests {
    func interval(_ from: Double, _ to: Double) -> DateInterval {
        DateInterval(start: Fixture.now.addingTimeInterval(from * 3600), end: Fixture.now.addingTimeInterval(to * 3600))
    }

    @Test func 겹치지_않으면_한_칸을_다_쓴다() {
        let slots = CalendarLayout.slots(for: [interval(0, 1), interval(1, 2)])
        #expect(slots.allSatisfy { $0.columns == 1 && $0.column == 0 })
    }

    @Test func 겹치면_칸을_나누고_빈_칸은_넓게_쓴다() {
        let slots = CalendarLayout.slots(for: [interval(0, 3), interval(0, 1), interval(1, 2), interval(0.5, 1)])
        #expect(slots.map(\.columns) == [3, 3, 3, 3])
        #expect(slots[0].column == 0 && slots[1].column == 1 && slots[3].column == 2)
        #expect(slots[2].column == 1 && slots[2].span == 2)
    }

    /// 어떤 배치에서도 같은 칸에서 시간이 겹치면 안 된다.
    @Test func 무작위_배치도_겹치지_않는다() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            let items = (0..<Int.random(in: 0...14, using: &random)).map { _ in
                let start = Double.random(in: 0...20, using: &random)
                return interval(start, start + Double.random(in: 0...4, using: &random))
            }
            let slots = CalendarLayout.slots(for: items, minimumLength: 900)
            for a in items.indices {
                #expect(slots[a].column + slots[a].span <= slots[a].columns)
                for b in items.indices where a < b {
                    let (x, y) = (DateInterval(start: items[a].start, duration: max(items[a].duration, 900)), DateInterval(start: items[b].start, duration: max(items[b].duration, 900)))
                    guard x.start < y.end, y.start < x.end else { continue }
                    let left = slots[a].column..<(slots[a].column + slots[a].span)
                    let right = slots[b].column..<(slots[b].column + slots[b].span)
                    #expect(!left.overlaps(right))
                }
            }
        }
    }

    @Test func 여러_날_일정은_주_안에서_줄을_나눈다() {
        let days = CalendarLayout.monthGrid(containing: Fixture.now, calendar: Fixture.calendar)[3]
        #expect(days.first == Fixture.date(2026, 12, 21))
        let bars = CalendarLayout.bars(
            for: [
                DateInterval(start: Fixture.date(2026, 12, 18), end: Fixture.date(2026, 12, 23)),
                DateInterval(start: Fixture.date(2026, 12, 23), end: Fixture.date(2026, 12, 24)),
                DateInterval(start: Fixture.date(2026, 12, 22), end: Fixture.date(2027, 1, 5)),
                DateInterval(start: Fixture.date(2026, 12, 28), end: Fixture.date(2026, 12, 29)),
            ], days: days, calendar: Fixture.calendar)
        #expect(bars.count == 3)
        #expect(bars[0] == .init(index: 0, row: 0, firstDay: 0, lastDay: 1, continuesBefore: true, continuesAfter: false))
        #expect(bars[1] == .init(index: 2, row: 1, firstDay: 1, lastDay: 6, continuesBefore: false, continuesAfter: true))
        #expect(bars[2] == .init(index: 1, row: 0, firstDay: 2, lastDay: 2, continuesBefore: false, continuesAfter: false))
    }

    @Test func 달력은_꽉_찬_주로_채운다() {
        for month in 1...12 {
            let weeks = CalendarLayout.monthGrid(containing: Fixture.date(2027, month, 15), calendar: Fixture.calendar)
            #expect((4...6).contains(weeks.count))
            #expect(weeks.allSatisfy { $0.count == 7 && Fixture.calendar.component(.weekday, from: $0[0]) == 2 })
            #expect(weeks.joined().contains(Fixture.date(2027, month, 1)))
        }
    }
}

@Suite struct ThreadEngineTests {
    typealias Message = ThreadEngine.Message
    let me = Person(id: "ME", name: "홍길동")
    let hana = Person(id: "U1", name: "김하나")

    func message(_ author: Person, _ text: String, minute: Double, to mentions: [Person] = [], acknowledged: Bool = false) -> Message {
        Message(authorID: author.id, authorName: author.name, text: text, sentAt: Fixture.now.addingTimeInterval(minute * 60), mentions: mentions, isAcknowledged: acknowledged)
    }

    func judge(_ messages: [Message], current: ThreadState? = nil, settledAt: Date? = nil) -> ThreadEngine.Verdict? {
        ThreadEngine.judge(messages: messages, me: me.id, current: current, settledAt: settledAt)
    }

    @Test func 나를_부르면_내_차례다() {
        #expect(judge([message(hana, "확인 부탁드립니다", minute: 0, to: [me])]) == .init(state: .myTurn))
    }

    @Test func 답하면_내_차례가_아니다() {
        let asked = message(hana, "확인 부탁드립니다", minute: 0, to: [me])
        #expect(judge([asked, message(me, "완료했습니다", minute: 5)]) == .init(state: .watching))
        #expect(judge([asked, message(me, "이 방향이 맞을까요?", minute: 5)]) == .init(state: .waiting, waitingOn: "김하나"))
    }

    @Test func 확인_이모지도_답이다() {
        #expect(judge([message(hana, "공유드립니다", minute: 0, to: [me], acknowledged: true)]) == .init(state: .watching))
    }

    @Test func 내가_물으면_상대를_기다린다() {
        #expect(judge([message(me, "일정 회신 부탁드립니다", minute: 0, to: [hana])]) == .init(state: .waiting, waitingOn: "김하나"))
    }

    @Test func 뒤에_다른_대화가_이어져도_놓친_멘션은_남는다() {
        let chul = Person(id: "U2", name: "이철수")
        let messages = [
            message(me, "공유드립니다", minute: 0), message(hana, "이 부분 확인 부탁드려요", minute: 1, to: [me]), message(chul, "저도 봤습니다", minute: 2),
        ]
        #expect(judge(messages)?.state == .myTurn)
    }

    @Test func 직접_정한_상태는_새_글이_와야_바뀐다() {
        let asked = message(hana, "확인 부탁드립니다", minute: 0, to: [me])
        let settled = Fixture.now.addingTimeInterval(600)
        #expect(judge([asked], current: .done, settledAt: settled) == nil)
        #expect(judge([asked, message(hana, "감사합니다", minute: 20)], current: .done, settledAt: settled) == nil)
        #expect(judge([asked, message(hana, "하나 더 부탁드려요", minute: 20, to: [me])], current: .done, settledAt: settled) == .init(state: .myTurn))
    }

    @Test func 기다리던_답이_오면_알아챈다() {
        let messages = [message(me, "가능하실까요?", minute: 0, to: [hana]), message(hana, "네 가능합니다", minute: 9)]
        #expect(judge(messages, current: .waiting, settledAt: Fixture.now.addingTimeInterval(60)) == .init(state: .watching))
    }

    @Test func 제목_만들기() {
        #expect(ThreadEngine.title(from: "*`R-19` 사진첩 보관 <@U06AAAAAAAA|홍길동>*") == "사진첩 보관")
        #expect(ThreadEngine.title(from: "<!here>\n안녕하세요.\n*[안내서 전달 v2.10]*") == "[안내서 전달 v2.10]")
        #expect(ThreadEngine.title(from: ":eyes:") == "제목 없는 스레드")
        #expect(ThreadEngine.title(from: String(repeating: "가", count: 200)).count == 60)
    }
}

@Suite struct FileSeriesTests {
    func file(_ name: String, project: String? = nil, at minute: Double = 0) -> FileItem {
        FileItem(projectID: project, name: name, modifiedAt: Fixture.now.addingTimeInterval(minute * 60))
    }

    @Test func 버전이_다른_파일을_묶는다() {
        let stacks = FileSeries.stacks(of: [
            file("guide_v2.4.xlsx"), file("guide_v4.6.xlsx"), file("guide_v2.10.xlsx", at: 50), file("guide_v2.10 (1).xlsx"), file("메모.txt", at: 90),
        ])
        #expect(stacks.map(\.title) == ["메모", "guide"])
        #expect(stacks[1].files.map(\.name) == ["guide_v4.6.xlsx", "guide_v2.10.xlsx", "guide_v2.10 (1).xlsx", "guide_v2.4.xlsx"])
    }

    @Test func 날짜로_시작하는_이름() {
        let names = ["261217_축제 준비 목록_v16.xlsx", "261201_축제 준비 목록_v9.xlsx", "261211_축제 준비 목록_v14.xlsx"]
        let stacks = FileSeries.stacks(of: names.map { file($0) })
        #expect(stacks.count == 1)
        #expect(stacks[0].latest.name == names[0])
        #expect(stacks[0].title == "축제 준비 목록")
        #expect(FileSeries(name: names[0]).versionLabel == "v16")
        #expect(FileSeries(name: "261215_QR_71.zip").versionLabel == "261215")
    }

    @Test func 자모가_풀린_이름도_같은_묶음이다() {
        let name = "안내서_v2.pdf"
        #expect(FileSeries(name: name.decomposedStringWithCanonicalMapping).key == FileSeries(name: name).key)
        #expect(FileSeries(name: "안내서.pdf").key != FileSeries(name: "안내서.xlsx").key)
        #expect(FileSeries.stacks(of: [file("a.txt", project: "1"), file("a.txt", project: "2")]).count == 2)
    }

    @Test func 저절로_붙은_이름은_묶지_않는다() {
        #expect(FileSeries.stacks(of: [file("image.png"), file("image.png"), file("스크린샷.png"), file("스크린샷.png")]).count == 4)
        #expect(FileSeries.stacks(of: [file("안내서.xlsx"), file("안내서 (1).xlsx")]).count == 1)
    }

    @Test(arguments: ["", ".", "v1", "_v2.xlsx", "999999.png", ".gitignore", "(1).txt", "파일"])
    func 이상한_이름도_안전하다(_ name: String) {
        #expect(FileSeries.stacks(of: [file(name)]).count == 1)
    }
}

@Suite struct NotificationPlannerTests {
    let rules = NotificationRules(briefingMinute: 540, isBriefingOn: true, skipsWeekendBriefing: true, defaultEventLead: 10, defaultTaskLead: 60, notifiesFollowUps: true)

    func plan(_ data: Dataset, rules: NotificationRules? = nil, external: [ExternalEvent] = []) -> [PlannedNotification] {
        NotificationPlanner(calendar: Fixture.calendar, rules: rules ?? self.rules).plan(data, external: external, now: Fixture.now)
    }

    @Test func 일정과_할_일과_스레드를_알린다() {
        let result = plan(Fixture.dataset())
        #expect(result.filter { $0.kind == .task }.map(\.fireAt) == [Fixture.date(2026, 12, 24, 14), Fixture.date(2026, 12, 24, 14, 50)])
        #expect(result.filter { $0.kind == .event }.map(\.fireAt) == [Fixture.date(2026, 12, 28, 9, 50), Fixture.date(2027, 1, 4, 9, 50)])
        #expect(result.filter { $0.kind == .followUp }.map(\.fireAt) == [Fixture.date(2026, 12, 24, 9)])
        #expect(result.first { $0.kind == .briefing }?.body == "오늘 마감 1건, 내 차례 스레드 1개")
    }

    @Test func 주말에는_요약을_보내지_않는다() {
        let days = plan(Fixture.dataset()).filter { $0.kind == .briefing }.map { Fixture.calendar.component(.day, from: $0.fireAt) }
        #expect(days == [24, 25, 28, 29])
    }

    @Test func 지난_알림과_끝난_일은_예약하지_않는다() {
        var data = Fixture.dataset()
        data.events = []
        data.threads = []
        data.tasks[0].status = .done
        #expect(plan(data).isEmpty)
        data.tasks[0].status = .todo
        data.tasks[0].dueAt = Fixture.date(2026, 12, 23, 18, 5)
        #expect(plan(data).filter { $0.kind == .task }.isEmpty)
    }

    @Test func 다른_앱이_알려_주는_일정은_건너뛴다() {
        let start = Fixture.date(2026, 12, 24, 11)
        let events = [
            ExternalEvent(id: "a", title: "겹침", start: start, isAllDay: false, hasOwnAlarm: true),
            ExternalEvent(id: "b", title: "알림 없음", start: start, isAllDay: false, hasOwnAlarm: false),
        ]
        #expect(plan(Dataset(), external: events).filter { $0.kind == .event }.map(\.title) == ["알림 없음"])
    }

    @Test func 개수를_넘기지_않고_ID가_겹치지_않는다() {
        var data = Dataset()
        for index in 0..<200 {
            data.tasks.append(TaskItem(title: "\(index)", dueAt: Fixture.now.addingTimeInterval(Double(index) * 600 + 7200), dueHasTime: true))
        }
        let result = plan(data)
        #expect(result.count == 60)
        #expect(Set(result.map(\.id)).count == 60)
        #expect(result == result.sorted { $0.fireAt < $1.fireAt })
    }
}
