import AppKit
import GadakCore
import SwiftUI
import Testing
@testable import GadakUI

/// 화면 밖 창에 앱을 띄우고 마우스와 키를 직접 보낸다.
final class Stage {
    let model: AppModel
    let window: NSWindow
    let host: NSView

    convenience init(_ screen: Screen, data: Dataset = SampleData.dataset()) throws {
        let model = try makeModel(data)
        model.screen = screen
        self.init(model: model, view: RootView())
    }

    /// 앱이 띄운 다른 창(팝오버 등)을 다룬다.
    init(window: NSWindow, model: AppModel) {
        self.window = window
        self.model = model
        host = window.contentView!
    }

    init(model: AppModel, view: some View) {
        NSApplication.shared.setActivationPolicy(.prohibited)
        // 화면 요소 이름은 손쉬운 사용 도구가 켜져 있을 때만 만들어진다.
        NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        self.model = model
        host = NSHostingView(rootView: AnyView(view.environment(model).koreanClock()))
        window = KeyWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1320, height: 840), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        settle(0.5)
    }

    deinit { MainActor.assumeIsolated { window.close() } }

    func settle(_ seconds: Double = 0.3) {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(seconds))
    }

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint) {
        let event = NSEvent.mouseEvent(
            with: type, location: NSPoint(x: point.x, y: host.bounds.height - point.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
        if type == .leftMouseDown, let view = (host.superview ?? host).hitTest(event.locationInWindow) { Self.acceptFirstMouse(view) }
        NSApplication.shared.sendEvent(event)
    }

    /// 앞에 있지 않은 창은 첫 누르기를 버린다. 테스트 창은 늘 뒤에 있으므로 이 규칙을 푼다.
    private static func acceptFirstMouse(_ view: NSView) {
        let accept: @convention(block) (NSView, NSEvent?) -> Bool = { _, _ in true }
        class_replaceMethod(object_getClass(view), #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(accept), "B@:@")
    }

    func click(_ point: CGPoint) {
        mouse(.leftMouseDown, point)
        settle(0.05)
        mouse(.leftMouseUp, point)
        settle()
    }

    func drag(from start: CGPoint, to end: CGPoint) {
        mouse(.leftMouseDown, start)
        for step in 1...10 {
            let ratio = Double(step) / 10
            mouse(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * ratio, y: start.y + (end.y - start.y) * ratio))
            settle(0.02)
        }
        mouse(.leftMouseUp, end)
        settle()
    }

    func key(_ characters: String, code: UInt16 = 0) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
            if type == .keyDown, window.performKeyEquivalent(with: event) { break }
            window.sendEvent(event)
        }
        settle(0.1)
    }

    func type(_ text: String) {
        (window.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        settle(0.15)
    }

    /// 이름으로 화면 요소를 찾는다. 꼭 같은 이름이 없으면 그 말이 들어간 첫 요소. 좌표는 창 왼쪽 위가 원점.
    func find(_ label: String, role: NSAccessibility.Role? = nil) -> CGRect? {
        let candidates = elements().filter { role == nil || $0.role == role }
        return (candidates.first { $0.label == label } ?? candidates.first { $0.label.contains(label) })?.frame
    }

    func elements() -> [(label: String, role: NSAccessibility.Role?, frame: CGRect)] {
        var result: [(String, NSAccessibility.Role?, CGRect)] = []
        func walk(_ node: AnyObject, _ depth: Int) {
            guard depth < 60, let onScreen = node.accessibilityFrame?() else { return }
            let inWindow = window.convertFromScreen(onScreen)
            let frame = CGRect(x: inWindow.minX, y: host.bounds.height - inWindow.maxY, width: inWindow.width, height: inWindow.height)
            // SwiftUI는 서식이 있는 글을 NSAttributedString으로 돌려주기도 한다.
            let text = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].compactMap { name -> String? in
                let selector = NSSelectorFromString(name)
                guard node.responds(to: selector), let value = node.perform(selector)?.takeUnretainedValue() else { return nil }
                return value as? String ?? (value as? NSAttributedString)?.string
            }.joined(separator: " ")
            result.append((text, node.accessibilityRole?(), frame))
            for child in node.accessibilityChildren?() ?? [] { walk(child as AnyObject, depth + 1) }
        }
        walk(host, 0)
        return result
    }
}

private final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

extension CGRect { var center: CGPoint { CGPoint(x: midX, y: midY) } }

@Suite(.serialized) struct InteractionTests {
    private func open(_ stage: Stage, _ label: String, role: NSAccessibility.Role? = nil) throws {
        let found = stage.find(label, role: role)
        let frame = try #require(found, "화면에 없음: \(label)")
        stage.click(frame.center)
    }

    @Test func 옆_막대로_모든_화면을_오간다() throws {
        let stage = try Stage(.today)
        for (label, screen) in [("캘린더", Screen.calendar), ("스레드, ", .threads), ("할 일, ", .tasks), ("댓글, ", .comments), ("파일", .files), ("앱 개편 TF, ", .project("p-app")), ("오늘, ", .today)] {
            try open(stage, label, role: .button)
            #expect(stage.model.screen == screen)
        }
        #expect(stage.model.errorMessage == nil)
    }

    @Test func 스레드를_열고_메모를_남기고_차례를_넘긴다() throws {
        let stage = try Stage(.today)
        try open(stage, "내 차례, 중요, 로그인 화면 문구", role: .button)
        stage.settle(0.5)
        #expect(stage.model.selection == .thread("t1"))
        #expect(stage.model.index.unread["t1"] == nil)

        let count = stage.model.index.comments[.thread("t1")]?.count ?? 0
        let composer = stage.elements().first { [.textField, .textArea].contains($0.role) && $0.label.contains("메모") }?.frame
        stage.click(try #require(composer).center)
        stage.type("두 번째 안으로 정함")
        stage.key("\r", code: 36)
        let comments = try #require(stage.model.index.comments[.thread("t1")])
        #expect(comments.count == count + 1 && comments.contains { $0.body == "두 번째 안으로 정함" && $0.origin == .memo })
    }

    @Test func 체크하면_완료되고_다시_누르면_되돌아온다() throws {
        let stage = try Stage(.tasks)
        let found = stage.find("로그인 오류 문구 고르기")
        let title = try #require(found)
        let box = stage.elements().first { $0.label.hasPrefix("완료하기") && abs($0.frame.midY - title.midY) < 10 }?.frame
        stage.click(try #require(box).center)
        #expect(stage.model.index.tasks["k1"]?.isDone == true)
        #expect(stage.model.index.tasks["k1"]?.completedAt != nil)
    }

    @Test func 할_일을_열어_제목을_고친다() throws {
        let stage = try Stage(.tasks)
        try open(stage, "로그인 오류 문구 고르기")
        #expect(stage.model.selection == .task("k1"))
        let found = stage.elements().first { $0.label.contains("로그인 오류 문구 고르기") && [.textField, .textArea].contains($0.role) }?.frame
        let field = try #require(found)
        stage.click(CGPoint(x: field.maxX - 6, y: field.midY))
        let responder = stage.window.firstResponder as? NSTextView
        let editor = try #require(responder)
        editor.selectAll(nil)
        stage.type("오류 문구 정하기")
        stage.key("\r", code: 36)
        #expect(stage.model.index.tasks["k1"]?.title == "오류 문구 정하기")
    }

    @Test func 빠른_추가() throws {
        let stage = try Stage(.today)
        let count = stage.model.data.tasks.count
        stage.model.overlay = .quickAdd
        stage.settle(0.5)
        let isTyping = stage.window.firstResponder is NSTextView
        #expect(isTyping, "창이 뜨면 바로 입력할 수 있어야 한다")
        stage.type("금요일까지 의자 세기 #봄")
        stage.key("\r", code: 36)
        #expect(stage.model.data.tasks.count == count + 1)
        #expect(stage.model.data.tasks.last?.title == "의자 세기")
        #expect(stage.model.overlay == nil)
    }

    @Test func Esc는_위에_뜬_창부터_닫는다() throws {
        let stage = try Stage(.today)
        stage.model.select(.task("k1"))
        stage.model.overlay = .search
        stage.settle(0.5)
        stage.key("\u{1b}", code: 53)
        #expect(stage.model.overlay == nil && stage.model.selection == .task("k1"))
        stage.key("\u{1b}", code: 53)
        #expect(stage.model.selection == nil)
    }

    @Test func 찾기에서_골라_연다() throws {
        let stage = try Stage(.today)
        stage.model.overlay = .search
        stage.settle(0.5)
        stage.type("디자인 시안 2차")
        stage.key("\r", code: 36)
        #expect(stage.model.overlay == nil && stage.model.selection == .thread("t3"))
    }

    @Test func 일정을_끌어_옮기고_길이를_바꾼다() throws {
        let stage = try Stage(.calendar)
        let model = stage.model
        let before = try #require(model.data.events.first { $0.id == "e2" })
        func block() throws -> CGRect {
            let found = stage.elements().first { $0.label.contains(before.title) && $0.frame.minX > 214 && $0.frame.height > 15 }?.frame
            return try #require(found)
        }
        let first = try block()
        // 한 시간은 50pt.
        stage.drag(from: CGPoint(x: first.midX, y: first.minY + 10), to: CGPoint(x: first.midX, y: first.minY + 60))
        let moved = try #require(model.data.events.first { $0.id == "e2" })
        #expect(moved.startAt == before.startAt.addingTimeInterval(3600))
        #expect(moved.endAt == before.endAt.addingTimeInterval(3600))

        let second = try block()
        stage.drag(from: CGPoint(x: second.midX, y: second.maxY - 2), to: CGPoint(x: second.midX, y: second.maxY + 23))
        let longer = try #require(model.data.events.first { $0.id == "e2" })
        #expect(longer.startAt == moved.startAt && longer.endAt == moved.endAt.addingTimeInterval(1800))
    }

    /// 화면에 떠 있는 팝오버. 창이 화면 밖에 있으므로 팝오버도 화면 밖에 뜬다.
    private func popover(over stage: Stage) throws -> Stage {
        stage.settle(0.6)
        let found = NSApplication.shared.windows.last { $0.isVisible && $0 !== stage.window && String(describing: Swift.type(of: $0)).contains("Popover") }
        return Stage(window: try #require(found, "팝오버가 뜨지 않음"), model: stage.model)
    }

    @Test func 빈_곳을_끌어_만든_일정을_바로_다시_열_수_있다() throws {
        let stage = try Stage(.calendar)
        let model = stage.model
        let day = stage.find("12월 26일", role: .button), hour = stage.elements().first { $0.label == "13:00" }?.frame
        let x = try #require(day).midX, y = try #require(hour).minY + 7
        stage.drag(from: CGPoint(x: x, y: y), to: CGPoint(x: x, y: y + 100))
        let editor = try popover(over: stage)
        editor.type("새 회의")
        try open(editor, "추가", role: .button)
        stage.settle(0.8)
        let event = try #require(model.data.events.last)
        #expect(event.title == "새 회의" && event.endAt.timeIntervalSince(event.startAt) == 7200)
        #expect(model.calendar.component(.hour, from: event.startAt) == 13 && model.calendar.component(.day, from: event.startAt) == 26)

        try open(stage, "새 회의", role: .button)
        try open(try popover(over: stage), "삭제", role: .button)
        stage.settle(0.6)
        #expect(!model.data.events.contains { $0.id == event.id })
    }

    @Test func 월간_보기에서_날짜를_눌러_일정을_만든다() throws {
        let stage = try Stage(.calendar)
        try open(stage, "월", role: .button)
        let before = stage.model.data.events.count
        let found = stage.elements().first { $0.label == "15" && $0.role == .button && $0.frame.minX > 214 }?.frame
        let number = try #require(found)
        stage.click(CGPoint(x: number.midX, y: number.maxY - 20))
        let editor = try popover(over: stage)
        editor.type("견적 받기")
        try open(editor, "추가", role: .button)
        stage.settle(0.6)
        #expect(stage.model.data.events.count == before + 1)
        #expect(stage.model.calendar.component(.day, from: try #require(stage.model.data.events.last).startAt) == 15)
        try open(stage, "주", role: .button)
    }

    @Test func 스레드_차례를_넘기고_다시_볼_날을_정한다() throws {
        let stage = try Stage(.threads)
        stage.model.select(.thread("t1"))
        stage.settle(0.5)
        let found = stage.elements().first { $0.label.contains("답변 대기") && $0.role == .button && $0.frame.minX > 930 && $0.frame.height > 40 }?.frame
        stage.click(try #require(found).center)
        #expect(stage.model.index.threads["t1"]?.state == .waiting)
        #expect(stage.model.index.threads["t1"]?.waitingOn == "이두리")
        try open(stage, "날짜 정하기", role: .button)
        try open(try popover(over: stage), "내일", role: .button)
        stage.settle(0.5)
        let day = try #require(stage.model.index.threads["t1"]?.followUpOn)
        #expect(stage.model.clock.day(day) == "내일")
    }

    @Test func 나를_부른_댓글을_처리한다() throws {
        let stage = try Stage(.comments)
        let count = stage.model.commentsForMe.count
        try open(stage, "처리함", role: .button)
        #expect(stage.model.commentsForMe.count == count - 1)
        try open(stage, "할 일로 만들기", role: .button)
        #expect(stage.model.commentsForMe.count == count - 2)
        #expect(stage.model.selection == .task(try #require(stage.model.data.tasks.last).id))
    }

    @Test func 공지_글을_붙여_넣어_내_몫만_가져온다() throws {
        let stage = try Stage(.project("p-event"))
        let count = stage.model.data.tasks.count
        stage.model.overlay = .importMessage
        stage.settle(0.5)
        stage.type("@홍길동 님\n• 12/28(월): 의자 빌리기 N-21\n• 12/30(수) 17:00까지: 안내판 만들기\n@이두리 님\n• 12/29(화): 마이크 점검")
        try open(stage, "할 일 2개 추가", role: .button)
        #expect(stage.model.overlay == nil)
        let added = stage.model.data.tasks.dropFirst(count)
        #expect(added.map(\.title) == ["의자 빌리기", "안내판 만들기"] && added.allSatisfy { $0.projectID == "p-event" && $0.isMine })
    }

    @Test func 프로젝트를_만든다() throws {
        let stage = try Stage(.today)
        stage.model.overlay = .newProject
        stage.settle(0.5)
        let count = stage.model.data.projects.count
        stage.type("가을 행사 TF")
        try open(stage, "만들기", role: .button)
        #expect(stage.model.overlay == nil && stage.model.data.projects.count == count + 1)
        #expect(stage.model.data.projects.last?.name == "가을 행사 TF")
    }

    @Test func 시작_안내를_마친다() throws {
        let stage = try Stage(.today, data: Dataset())
        stage.model.preferences.hasFinishedWelcome = false
        stage.model.overlay = .welcome
        stage.settle(0.5)
        try open(stage, "시작하기", role: .button)
        #expect(stage.model.overlay == nil && stage.model.preferences.hasFinishedWelcome)
    }
}
