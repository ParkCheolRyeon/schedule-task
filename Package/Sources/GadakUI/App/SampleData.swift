import AppKit
import GadakCore
import SwiftUI

/// 화면 확인, 테스트, README 그림에 쓰는 가상 데이터. 실제 사람이나 회사와 관계없다.
public enum SampleData {
    /// 2026년 12월 23일 수요일 14:20.
    public static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 14, minute: 20))!

    private static func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now))!
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start)!
    }

    public static func dataset() -> Dataset {
        var data = Dataset()
        let app = Project(id: "p-app", name: "앱 개편 TF", dye: .jjok, sortOrder: 0)
        let event = Project(id: "p-event", name: "봄 행사 TF", dye: .chija, sortOrder: 1)
        let ops = Project(id: "p-ops", name: "운영", dye: .ssuk, sortOrder: 2)
        data.projects = [app, event, ops]

        func thread(
            _ id: String, _ project: Project, _ title: String, _ codes: [String], _ state: ThreadState, author: String, from: Date, last: Date, replies: Int,
            waitingOn: String? = nil, next: String? = nil, summary: String = "", followUp: Date? = nil, important: Bool = false, read: Bool = true
        ) {
            data.threads.append(
                ThreadItem(
                    id: id, projectID: project.id, title: title, summary: summary, codes: codes, authorName: author, state: state, settledAt: last, waitingOn: waitingOn, nextAction: next,
                    followUpOn: followUp, lastActivityAt: last, lastReadAt: read ? last : from, replyCount: replies, isImportant: important, createdAt: from))
        }
        func say(_ thread: String, _ name: String, _ body: String, _ date: Date, mine: Bool = false, calls: Bool = false) {
            data.comments.append(Comment(subject: .thread(thread), origin: .slack, authorName: name, isMine: mine, mentionsMe: calls, body: body, createdAt: date))
        }
        func memo(_ subject: Subject, _ body: String, _ date: Date) { data.comments.append(Comment(subject: subject, authorName: "홍길동", isMine: true, body: body, createdAt: date)) }

        thread("t1", app, "로그인 화면 문구 확인 요청", ["M-04"], .myTurn, author: "김하나", from: at(-6, 10), last: at(0, 11, 42), replies: 9, next: "비밀번호 오류 문구 두 안 가운데 고르기", summary: "오류 문구를 두 안으로 줄였고, 고른 안으로 오늘 안에 반영하기로 했다.", important: true, read: false)
        say("t1", "김하나", "로그인 화면 문구 초안입니다. *오류 문구*만 봐 주시면 됩니다.", at(-6, 10))
        say("t1", "홍길동", "1안이 짧아서 좋은데, 다음에 무엇을 해야 하는지가 빠져 있어요. 한 줄 더 넣어 주실 수 있나요?", at(-5, 14, 10), mine: true)
        say("t1", "김하나", "반영해서 두 안으로 줄였습니다.\n1안: 비밀번호가 다릅니다. 다시 입력해 주세요.\n2안: 비밀번호가 맞지 않습니다. 재설정하려면 아래를 누르세요.", at(-1, 17, 30))
        say("t1", "이두리", "@홍길동 어느 쪽으로 갈까요? 오늘 17:00까지 정해 주시면 이번 배포에 넣겠습니다.", at(0, 11, 42), calls: true)
        memo(.thread("t1"), "2안 쪽이 나음. 재설정 링크 위치만 확인하고 답하기.", at(0, 12, 5))

        thread("t2", app, "결제 단계 오류 재현 방법", ["M-11"], .myTurn, author: "이두리", from: at(-3, 9), last: at(0, 9, 15), replies: 5, next: "재현 영상 보고 원인 적기", read: false)
        say("t2", "이두리", "카드 등록 중에 뒤로 가면 빈 화면이 나옵니다.", at(-3, 9))
        say("t2", "박세찬", "안드로이드에서만 나와요. 영상 올렸습니다.", at(-1, 16))
        say("t2", "이두리", "@홍길동 원인 확인 부탁드려요.", at(0, 9, 15), calls: true)

        thread("t3", app, "디자인 시안 2차 전달 일정", ["M-04", "M-07"], .waiting, author: "홍길동", from: at(-9, 11), last: at(-4, 15, 20), replies: 6, waitingOn: "김하나", summary: "2차 시안은 이번 주 안에 받기로 했다.", followUp: at(0))
        say("t3", "홍길동", "2차 시안은 언제쯤 볼 수 있을까요?", at(-9, 11), mine: true)
        say("t3", "김하나", "이번 주 안에 드릴게요.", at(-5, 10))
        say("t3", "홍길동", "네, 받으면 바로 개발 일정 잡겠습니다.", at(-4, 15, 20), mine: true)

        thread("t4", app, "알림 설정 화면 구조", ["M-07"], .waiting, author: "홍길동", from: at(-2, 13), last: at(-1, 10, 5), replies: 3, waitingOn: "이두리", followUp: at(2))
        say("t4", "홍길동", "설정을 한 화면으로 합치는 안입니다. 의견 부탁드려요.", at(-1, 10, 5), mine: true)
        thread("t5", app, "테스트 계정 정리", ["M-02"], .watching, author: "박세찬", from: at(-12, 10), last: at(-7, 18), replies: 8)
        thread("t6", app, "접근성 점검 결과 공유", ["M-15"], .watching, author: "김하나", from: at(-4, 9), last: at(-2, 11), replies: 2)
        thread("t7", app, "첫 배포 일정 확정", ["M-01"], .done, author: "이두리", from: at(-20, 9), last: at(-10, 9), replies: 14)
        thread("t8", app, "로그인 버튼 색 대비", ["M-04"], .done, author: "김하나", from: at(-16, 9), last: at(-13, 9), replies: 4)

        thread("t9", event, "신청 안내 메일 발송 전 확인", ["N-03"], .myTurn, author: "최나리", from: at(-2, 9), last: at(-1, 18, 40), replies: 4, next: "수신자 목록 숫자 맞춰 보기", important: true, read: false)
        say("t9", "최나리", "수신자 412명으로 준비했습니다. 발송 전에 한 번 봐 주세요.", at(-2, 9))
        say("t9", "최나리", "@홍길동 내일 오전에 보내려고 합니다. 확인되셨을까요?", at(-1, 18, 40), calls: true)
        thread("t10", event, "행사장 도면 받기", ["N-08"], .waiting, author: "홍길동", from: at(-8, 14), last: at(-6, 10), replies: 2, waitingOn: "정다온", followUp: at(1))
        thread("t11", event, "강연 순서 확정", ["N-05"], .waiting, author: "홍길동", from: at(-3, 14), last: at(-1, 13), replies: 7, waitingOn: "최나리")
        thread("t12", event, "포스터 인쇄 견적", ["N-06"], .watching, author: "정다온", from: at(-5, 9), last: at(-3, 15), replies: 3)
        thread("t13", event, "참가 신청 폼 항목", ["N-03"], .done, author: "최나리", from: at(-18, 9), last: at(-11, 9), replies: 11)
        thread("t14", ops, "서버 점검 공지 문안", [], .watching, author: "박세찬", from: at(-1, 9), last: at(-1, 11), replies: 1)

        func task(
            _ id: String, _ project: Project, _ title: String, _ codes: [String] = [], thread: String? = nil, due: Date? = nil, timed: Bool = false, status: TaskStatus = .todo,
            priority: Priority = .none, important: Bool = false, owner: String? = nil, plan: Date? = nil, minutes: Int = 60, notes: String = "", history: [DueChange] = []
        ) {
            data.tasks.append(
                TaskItem(
                    id: id, projectID: project.id, threadID: thread, title: title, notes: notes, codes: codes, status: status, priority: priority, isImportant: important,
                    ownerName: owner ?? "홍길동", isMine: owner == nil, dueAt: due, dueHasTime: timed, plannedStartAt: plan, plannedMinutes: minutes, dueHistory: history,
                    completedAt: status == .done ? at(-1) : nil, createdAt: at(-10)))
        }
        task("k1", app, "로그인 오류 문구 고르기", ["M-04"], thread: "t1", due: at(0, 17), timed: true, priority: .high, important: true)
        task(
            "k2", app, "결제 오류 원인 찾기", ["M-11"], thread: "t2", due: at(0), status: .doing, plan: at(0, 15), minutes: 90, notes: "안드로이드에서 카드 등록 중 뒤로 가면 빈 화면.\n기기 두 대에서 먼저 재현해 보기.",
            history: [DueChange(from: at(-2), to: at(-1), at: at(-3), reason: "재현이 안 돼 하루 미룸"), DueChange(from: at(-1), to: at(0), at: at(-1), reason: "영상 확인이 먼저")])
        task("k3", event, "수신자 목록 검토", ["N-03"], thread: "t9", due: at(-1), important: true)
        task("k4", event, "행사 예산안 정리", ["N-01"], due: at(1), priority: .medium, plan: at(1, 10), minutes: 120)
        task("k5", app, "알림 설정 화면 만들기", ["M-07"], thread: "t4", due: at(2), history: [DueChange(from: at(0), to: at(2), at: at(-1), reason: "의견을 받은 뒤 시작")])
        task("k6", ops, "주간 보고 쓰기", due: at(2, 11), timed: true)
        task("k7", app, "접근성 점검 결과 반영", ["M-15"], due: at(5))
        task("k8", event, "포스터 문구 다듬기", ["N-06"])
        task("k9", ops, "회의실 예약 규칙 정리")
        task("k10", app, "지난 배포 회고 쓰기", ["M-01"], due: at(8), priority: .low)
        task("k11", event, "행사장 도면 전달", ["N-08"], thread: "t10", due: at(1), status: .waiting, owner: "정다온")
        task("k12", app, "2차 시안 전달", ["M-04"], thread: "t3", due: at(2), status: .waiting, owner: "김하나")
        task("k13", app, "테스트 기기 빌리기", ["M-02"], status: .done)
        task("k14", event, "행사 이름 후보 모으기", ["N-01"], status: .done)
        data.checklist = [
            ChecklistItem(id: "c1", taskID: "k2", title: "기기에서 재현하기", isDone: true, sortOrder: 0), ChecklistItem(id: "c2", taskID: "k2", title: "화면 전환 기록 확인", sortOrder: 1),
            ChecklistItem(id: "c3", taskID: "k2", title: "고친 뒤 영상 남기기", sortOrder: 2),
        ]
        memo(.task("k2"), "뒤로 가기에서 결제 상태가 초기화되는 것으로 보임.", at(0, 10, 30))

        data.events = [
            EventItem(id: "e1", projectID: app.id, title: "앱 개편 주간회의", startAt: at(0, 10), endAt: at(0, 11), location: "3층 회의실", recurrence: Recurrence(frequency: .weekly)),
            EventItem(id: "e2", projectID: event.id, title: "행사 순서 맞추기", startAt: at(0, 16, 30), endAt: at(0, 17, 30), location: "온라인"),
            EventItem(id: "e3", projectID: ops.id, title: "일대일 면담", startAt: at(1, 14), endAt: at(1, 14, 30)),
            EventItem(id: "e4", projectID: app.id, title: "디자인 검토", startAt: at(1, 14), endAt: at(1, 15, 30), location: "2층"),
            EventItem(id: "e5", projectID: event.id, title: "행사장 답사", startAt: at(2, 13, 30), endAt: at(2, 16)),
            EventItem(id: "e6", projectID: event.id, title: "신청 받는 기간", startAt: at(-2), endAt: at(4), isAllDay: true),
            EventItem(id: "e7", projectID: app.id, title: "아침 점검", startAt: at(-16, 9, 30), endAt: at(-16, 9, 45), recurrence: Recurrence(frequency: .weekdays)),
        ]

        func file(_ id: String, _ project: Project, _ name: String, _ days: Int, _ size: Int64, path: String? = nil, by: String? = nil, links: [Subject] = []) {
            data.files.append(FileItem(id: id, projectID: project.id, name: name, path: path, sizeBytes: size, modifiedAt: at(days, 16), sharedBy: by))
            for subject in links { data.link(file: id, to: subject) }
        }
        let folder = "/Users/hong/Documents/앱 개편"
        file("f1", app, "로그인 화면 시안_v1.pdf", -9, 2_140_000, path: folder + "/로그인 화면 시안_v1.pdf")
        file("f2", app, "로그인 화면 시안_v2.pdf", -5, 2_310_000, path: folder + "/로그인 화면 시안_v2.pdf")
        file("f3", app, "로그인 화면 시안_v3.pdf", -1, 2_480_000, path: folder + "/로그인 화면 시안_v3.pdf", links: [.thread("t1"), .task("k1")])
        file("f4", app, "결제 오류 재현.mp4", -1, 18_600_000, by: "박세찬", links: [.thread("t2"), .task("k2")])
        file("f5", event, "수신자 목록 1221.xlsx", -2, 84_000, by: "최나리", links: [.thread("t9"), .task("k3")])
        file("f6", event, "행사 예산안.xlsx", -3, 46_000, path: "/Users/hong/Documents/봄 행사/행사 예산안.xlsx", links: [.task("k4")])
        file("f7", event, "포스터 초안.png", -4, 5_400_000, by: "정다온")
        file("f8", ops, "주간 보고 양식.docx", -20, 32_000, path: "/Users/hong/Documents/주간 보고 양식.docx")
        return data
    }

    public static func model(data: Dataset = dataset(), isFresh: Bool = false) throws -> SampleModel {
        Fonts.register()
        let storage = try Storage()
        try storage.save(from: Dataset(), to: isFresh ? Dataset() : data)
        let defaults = UserDefaults(suiteName: "gadak.sample.\(UUID().uuidString)")!
        let preferences = Preferences(store: defaults)
        preferences.myName = "홍길동"
        preferences.hasFinishedWelcome = true
        let work = SystemCalendar(id: "work", title: "업무", account: "Google", color: NSColor(hex: 0x4F7CAC), isWritable: true)
        let holiday = SystemCalendar(id: "holiday", title: "대한민국 공휴일", account: "iCloud", color: NSColor(hex: 0x7A8594), isWritable: false)
        let samples = isFresh ? [] : [
            SystemEvent(eventID: "s1", calendarID: "work", title: "전사 공유회", start: at(2, 10), end: at(2, 11), isAllDay: false, color: work.color, location: "대강당", notes: "", isWritable: true, isRecurring: false, hasAlarm: true),
            SystemEvent(eventID: "s2", calendarID: "holiday", title: "성탄절", start: at(2), end: at(3), isAllDay: true, color: holiday.color, location: "", notes: "", isWritable: false, isRecurring: false, hasAlarm: false),
            SystemEvent(eventID: "s3", calendarID: "work", title: "점심 약속", start: at(0, 12), end: at(0, 13), isAllDay: false, color: work.color, location: "", notes: "", isWritable: true, isRecurring: false, hasAlarm: false),
        ]
        let model = try AppModel(
            storage: storage, preferences: preferences, calendars: CalendarService(samples: samples, calendars: isFresh ? [] : [work, holiday], access: isFresh ? .notAsked : .granted),
            notifications: NotificationService(isEnabled: false), slack: SlackService(keychain: nil), supportFolder: nil, now: now)
        return SampleModel(model: model)
    }
}

/// 스냅숏 도구가 화면 하나를 고르는 손잡이.
public struct SampleModel {
    let model: AppModel

    public enum Shot: String, CaseIterable {
        case today, week, month, day, threads, threadDetail, flow, tasks, board, taskDetail, comments, files, fileDetail, project, quickAdd, quickAddTyped, search, importMessage, importTyped, welcome, empty, menuBar, settings, editor, code
    }

    public func view(_ shot: Shot) -> AnyView { AnyView(AnyView(content(shot)).environment(model).koreanClock()) }

    private func content(_ shot: Shot) -> any View {
        let defaults = UserDefaults.standard
        switch shot {
        case .today, .empty: model.screen = .today
        case .week, .month, .day:
            model.screen = .calendar
            defaults.set(shot.rawValue, forKey: "calendarMode")
        case .threads, .threadDetail, .flow:
            model.screen = .threads
            defaults.set(shot == .flow ? "flow" : "columns", forKey: "threadsMode")
            if shot == .threadDetail { model.selection = .thread("t1") }
        case .tasks, .board, .taskDetail:
            model.screen = .tasks
            defaults.set(shot == .board ? "board" : "list", forKey: "tasksMode")
            if shot == .taskDetail { model.selection = .task("k2") }
        case .comments: model.screen = .comments
        case .files: model.screen = .files
        case .fileDetail:
            model.screen = .files
            model.selection = .file("f3")
        case .project: model.screen = .project("p-app")
        case .quickAdd: model.overlay = .quickAdd
        case .quickAddTyped: return QuickAddField(isLarge: true, text: "내일 오후 3시 행사 순서 회의 1시간 #봄 N-05") {}.frame(width: 620).padding(24).background(Palette.canvas)
        case .search: return SearchPalette(query: "로그인") {}.frame(width: 620).padding(24).background(Palette.canvas)
        case .importMessage: model.overlay = .importMessage
        case .importTyped: return ImportSheet(text: Self.notice) {}.frame(width: 860, height: 560)
        case .welcome: model.overlay = .welcome
        case .menuBar: return MenuBarView()
        case .settings: return SettingsView()
        case .editor: return EventEditor(draft: model.newDraft(start: SampleData.now, end: SampleData.now.addingTimeInterval(3600))) {}.background(Palette.canvas)
        case .code: return CodeCollection(code: "M-04").frame(width: 380).background(Palette.canvas)
        }
        return RootView()
    }

    private static let notice = """
        *이번 주 할 일 정리*
        @홍길동 님
        • 12/28(월): 안내 페이지 교체 `M-09`
        • 12/30(수) 17:00까지: 문구 검수 `M-04`
        • ~12/21(월): 테스트 기기 빌리기~
        @김하나 님
        • 12/29(화): 2차 시안 전달 `M-04`
            ◦ 모바일 화면 먼저
        """

    /// 자기 크기대로 그릴 화면(작은 창)인지.
    public static func isPanel(_ shot: Shot) -> Bool { [.menuBar, .settings, .editor, .code, .quickAddTyped, .search, .importTyped].contains(shot) }
}
