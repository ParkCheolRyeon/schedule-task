import GadakCore
import SwiftUI

/// 스레드 상태를 매듭 모양으로 보여 준다.
/// 꽉 찬 붉은 매듭 = 내 차례, 빈 고리 = 답변 대기, 작은 점 = 지켜보는 중, 체크 = 완료.
struct Knot: View {
    var state: ThreadState
    var tint: Color

    var body: some View {
        ZStack {
            // 실이 매듭 뒤로 비치지 않게 바탕색으로 한 번 가린다.
            Circle().fill(Palette.canvas).frame(width: 14, height: 14)
            switch state {
            case .myTurn:
                Circle().fill(Palette.signal).frame(width: 11, height: 11)
            case .waiting:
                Circle().strokeBorder(tint, lineWidth: 2.2).frame(width: 11, height: 11)
            case .watching:
                Circle().fill(tint).frame(width: 6, height: 6)
            case .done:
                Image(systemName: "checkmark").font(.system(size: 8, weight: .black)).foregroundStyle(Palette.fainter)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityLabel(state.label)
    }
}

/// 매듭과 할 일 체크 칸이 같은 세로선에 서도록 맞춘 값.
enum StrandMetrics {
    static let center: CGFloat = 18
    static let textInset: CGFloat = 36
}

/// 같은 실에 꿰인 줄. 위아래 줄과 실로 이어진다.
struct StrandRow<Mark: View, Content: View>: View {
    var tint: Color
    var isFirst: Bool
    var isLast: Bool
    /// 매듭 중심의 높이. 첫 줄 글자의 가운데에 맞춘다.
    var knotCenter: CGFloat = 18
    @ViewBuilder var mark: Mark
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.leading, StrandMetrics.textInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topLeading) {
                GeometryReader { proxy in
                    let top = isFirst ? knotCenter : 0
                    let bottom = isLast ? knotCenter : proxy.size.height
                    Rectangle().fill(tint.opacity(0.45)).frame(width: 2, height: max(0, bottom - top)).offset(x: StrandMetrics.center - 1, y: top)
                    mark.position(x: StrandMetrics.center, y: knotCenter)
                }
            }
    }
}

/// 목록에서 스레드 한 줄.
struct ThreadRow: View {
    @Environment(AppModel.self) private var model
    var thread: ThreadItem
    var isFirst: Bool
    var isLast: Bool
    var showsProject = false

    var body: some View {
        let unread = model.index.unread[thread.id] ?? 0
        let isSelected = model.selection == .thread(thread.id)
        Button {
            model.select(isSelected ? nil : .thread(thread.id))
        } label: {
            StrandRow(tint: model.project(thread.projectID).tint, isFirst: isFirst, isLast: isLast) {
                Knot(state: thread.state, tint: model.project(thread.projectID).tint)
            } content: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if thread.isImportant { ImportantMark() }
                        Text(thread.title).style(.strong, thread.state == .done ? Palette.faint : Palette.ink).lineLimit(1)
                        if unread > 0 { UnreadBadge(count: unread) }
                        Spacer(minLength: 4)
                        Text(model.clock.ago(thread.lastActivityAt)).style(.small, Palette.fainter).fixedSize()
                    }
                    let headline = model.headline(of: thread)
                    if !headline.isEmpty { Text(headline).style(.small, Palette.faint).lineLimit(1) }
                    ThreadMeta(thread: thread, showsProject: showsProject)
                }
                .padding(.vertical, 9)
                .padding(.trailing, 10)
            }
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle(isSelected: isSelected))
        .contextMenu { ThreadMenu(thread: thread) }
        .accessibilityElement(children: .combine)
    }
}

/// 코드, 기다리는 사람, 다시 볼 날.
struct ThreadMeta: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hiddenCode) private var hiddenCode
    var thread: ThreadItem
    var showsProject = false

    var body: some View {
        let codes = thread.codes.filter { $0 != hiddenCode }
        let hasMeta = !codes.isEmpty || thread.waitingOn != nil || thread.followUpOn != nil || showsProject
        if hasMeta {
            FlowLayout(spacing: 6) {
                if showsProject, let project = model.project(thread.projectID) { Text(project.name).style(.small, project.dye.color).lineLimit(1) }
                ForEach(codes.prefix(4), id: \.self) { CodeChip(code: $0) }
                if codes.count > 4 { Text("+\(codes.count - 4)").style(.tiny, Palette.fainter) }
                if thread.state == .waiting, let name = thread.waitingOn { Label("\(name) 님 답변 대기", systemImage: "hourglass").labelStyle(TightLabelStyle()) }
                if thread.state != .done, let day = thread.followUpOn {
                    let isDue = model.clock.days(to: day) <= 0
                    Label("\(model.clock.day(day)) 확인", systemImage: "flag").labelStyle(TightLabelStyle(color: isDue ? Palette.signal : Palette.faint))
                }
            }
            .padding(.top, 2)
        }
    }
}

struct ThreadMenu: View {
    @Environment(AppModel.self) private var model
    var thread: ThreadItem

    var body: some View {
        ForEach(ThreadState.allCases, id: \.self) { state in
            Button(state.label) { model.change("스레드 상태 바꾸기") { $0.passThread(thread.id, to: state) } }.disabled(thread.state == state)
        }
        Divider()
        Button(thread.isImportant ? "중요 표시 빼기" : "중요 표시") { model.change("중요 표시") { $0.updateThread(thread.id) { $0.isImportant.toggle() } } }
        Menu("다시 확인할 날") {
            ForEach(QuickDay.choices(model.clock), id: \.title) { choice in
                Button(choice.title) { model.change("확인할 날 정하기") { $0.updateThread(thread.id) { $0.followUpOn = choice.date } } }
            }
            if thread.followUpOn != nil { Button("날짜 지우기") { model.change("확인할 날 지우기") { $0.updateThread(thread.id) { $0.followUpOn = nil } } } }
        }
        if let url = thread.permalink.flatMap(URL.init) { Button("슬랙에서 열기") { NSWorkspace.shared.open(url) } }
        Divider()
        Button("스레드 삭제", role: .destructive) { model.change("스레드 삭제") { $0.deleteThread(thread.id) } }
    }
}

/// "내일", "다음 주 월요일"처럼 한 번에 고르는 날짜.
struct QuickDay {
    var title: String
    var date: Date

    static func choices(_ clock: KoreanClock) -> [QuickDay] {
        let calendar = clock.calendar
        let today = calendar.startOfDay(for: clock.now)
        func after(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today) ?? today }
        let toMonday = (9 - calendar.component(.weekday, from: today)) % 7
        return [
            QuickDay(title: "오늘", date: today), QuickDay(title: "내일", date: after(1)), QuickDay(title: "모레", date: after(2)),
            QuickDay(title: "다음 주 월요일", date: after(toMonday == 0 ? 7 : toMonday)),
        ]
    }
}

/// 스레드 여러 개를 실 하나에 꿴 목록.
struct ThreadStrand: View {
    var threads: [ThreadItem]
    var showsProject = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(threads) { thread in
                ThreadRow(thread: thread, isFirst: thread.id == threads.first?.id, isLast: thread.id == threads.last?.id, showsProject: showsProject)
            }
        }
    }
}
