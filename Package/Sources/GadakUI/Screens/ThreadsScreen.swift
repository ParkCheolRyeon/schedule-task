import GadakCore
import SwiftUI

struct ThreadsScreen: View {
    @Environment(AppModel.self) private var model
    @AppStorage("threadsMode") private var mode = Mode.columns
    @State private var query = ""

    enum Mode: String { case columns, flow }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "스레드", subtitle: subtitle) {
                TextField("제목, 코드, 이름으로 거르기", text: $query, prompt: .hint("제목, 코드, 이름으로 거르기")).accessibilityLabel("제목, 코드, 이름으로 거르기").fieldBox().frame(width: 200)
                SegmentPicker(selection: $mode, options: [(.columns, "나란히"), (.flow, "흐름")])
                Button("공지 글에서 가져오기") { model.overlay = .importMessage }.buttonStyle(SolidButtonStyle())
            }
            if model.data.threads.isEmpty {
                EmptyState("아직 스레드가 없습니다", symbol: "bubble.left.and.bubble.right", message: "설정에서 슬랙을 연결하고 프로젝트에 채널을 지정하면 스레드가 들어옵니다. 긴 공지 글은 붙여 넣기만 해도 할 일로 나눠 드립니다.") {
                    Button("프로젝트 만들기") { model.overlay = .newProject }.buttonStyle(SolidButtonStyle(kind: .primary))
                    Button("공지 글 붙여 넣기") { model.overlay = .importMessage }.buttonStyle(SolidButtonStyle())
                }
            } else if mode == .columns {
                ThreadColumns(query: query)
            } else {
                ThreadFlow(query: query)
            }
        }
    }

    private var subtitle: String {
        let open = model.openThreads
        let turns = open.count { $0.state == .myTurn }
        let waiting = open.count { $0.state == .waiting }
        return "열린 스레드 \(open.count)개 가운데 내 차례 \(turns)개, 답변 대기 \(waiting)개"
    }
}

extension AppModel {
    func matches(_ thread: ThreadItem, _ query: String) -> Bool {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return true }
        let text = ([thread.title, thread.summary, thread.authorName, thread.waitingOn ?? "", thread.nextAction ?? ""] + thread.codes).joined(separator: " ").lowercased()
        return words.allSatisfy { text.contains($0) }
    }

    /// 스레드가 하나라도 있는 프로젝트. 프로젝트 없는 스레드도 한 칸으로 모은다.
    var threadProjects: [Project?] {
        let used = Set(data.threads.map(\.projectID))
        let projects: [Project?] = activeProjects.filter { used.contains($0.id) || $0.slackChannelID != nil }
        return used.contains(nil) ? projects + [nil] : projects
    }
}

/// 프로젝트를 나란히 놓고 각각 누구 차례인지 본다.
private struct ThreadColumns: View {
    @Environment(AppModel.self) private var model
    var query: String

    var body: some View {
        GeometryReader { proxy in
            let projects = model.threadProjects
            let width = max(300, proxy.size.width / Double(max(1, projects.count)))
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(projects.indices, id: \.self) { index in
                        ThreadColumn(project: projects[index], query: query)
                            .frame(width: width)
                            .overlay(alignment: .leading) { if index > 0 { Rectangle().fill(Palette.line).frame(width: 1) } }
                    }
                }
                .frame(height: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }
}

private struct ThreadColumn: View {
    @Environment(AppModel.self) private var model
    var project: Project?
    var query: String
    @State private var showsDone = false

    /// 완료한 스레드는 최근 것부터 이만큼만 펼친다.
    private static let doneLimit = 40

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    Capsule().fill(project.tint).frame(width: 18, height: 4)
                    Text(project?.name ?? "프로젝트 없음").style(.title).lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 10)
                let open = [ThreadState.myTurn, .waiting, .watching].map { state in (state, threads(state)) }
                if open.allSatisfy({ $0.1.isEmpty }) {
                    Text(query.isEmpty ? "열린 스레드가 없습니다." : "맞는 스레드가 없습니다.").style(.body, Palette.faint).padding(.horizontal, 10)
                }
                ForEach(open, id: \.0) { state, threads in
                    if !threads.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            SectionTitle(state.label, count: threads.count).padding(.horizontal, 10)
                            ThreadStrand(threads: threads)
                        }
                    }
                }
                let done = threads(.done)
                if !done.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        SectionTitle("완료", count: done.count) {
                            Button(showsDone ? "접기" : "펼치기") { withAnimation(.snappy(duration: 0.2)) { showsDone.toggle() } }.buttonStyle(.plain).style(.smallStrong, Palette.accent)
                        }
                        .padding(.horizontal, 10)
                        if showsDone || !query.isEmpty {
                            ThreadStrand(threads: Array(done.prefix(Self.doneLimit)))
                            if done.count > Self.doneLimit { Text("최근 \(Self.doneLimit)개만 보입니다. 나머지는 ⌘K로 찾을 수 있습니다.").style(.small, Palette.fainter).padding(.horizontal, 10) }
                        }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 28)
        }
    }

    private func threads(_ state: ThreadState) -> [ThreadItem] { model.threads(in: project?.id, state).filter { model.matches($0, query) } }
}

/// 스레드마다 실 하나. 매듭은 글이 오간 때, 오른쪽 끝은 지금 누구 손에 있는지.
/// 어느 실이 며칠째 멈춰 있는지 한눈에 보인다.
private struct ThreadFlow: View {
    @Environment(AppModel.self) private var model
    var query: String
    @State private var span = 28

    private let titleWidth = 270.0
    /// 오늘 오른쪽으로 보여 줄 날 수(확인할 날 표시용).
    private let ahead = 7

    var body: some View {
        let projects = model.threadProjects
        VStack(spacing: 0) {
            axis.padding(.horizontal, 24)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(projects.indices, id: \.self) { index in
                        let threads = rows(projects[index])
                        if !threads.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(projects[index]?.name ?? "프로젝트 없음").style(.heading, projects[index].tint).padding(.bottom, 4)
                                ForEach(threads) { row($0, tint: projects[index].tint) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 28)
            }
        }
    }

    /// 열린 스레드와, 보이는 기간 안에 끝난 스레드. 오래 멈춘 것이 위로 온다.
    private func rows(_ project: Project?) -> [ThreadItem] {
        [ThreadState.myTurn, .waiting, .watching].flatMap { model.threads(in: project?.id, $0) }.filter { model.matches($0, query) }
    }

    private var start: Date { model.calendar.date(byAdding: .day, value: -span, to: model.calendar.startOfDay(for: model.now)) ?? model.now }

    private func x(_ date: Date, width: Double) -> Double {
        let total = Double(span + ahead + 1) * 86_400
        return min(max(date.timeIntervalSince(start) / total, 0), 1) * width
    }

    private var axis: some View {
        HStack(spacing: 0) {
            SegmentPicker(selection: $span, options: [(14, "2주"), (28, "4주"), (56, "8주")]).frame(width: titleWidth, alignment: .leading)
            Canvas { context, size in
                let step = span > 28 ? 7 : span > 14 ? 4 : 2
                for offset in stride(from: 0, through: span + ahead, by: step) {
                    guard let day = model.calendar.date(byAdding: .day, value: offset, to: start) else { continue }
                    let isNearToday = abs(offset - span) < step
                    if isNearToday { continue }
                    context.draw(Text(model.clock.shortDay(day)).font(TextStyle.tiny.font).foregroundStyle(Palette.fainter), at: CGPoint(x: x(day, width: size.width), y: 14), anchor: .leading)
                }
                context.draw(Text("지금").font(TextStyle.tiny.font).foregroundStyle(Palette.signal), at: CGPoint(x: x(model.now, width: size.width), y: 14), anchor: .center)
            }
            .frame(height: 28)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private func row(_ thread: ThreadItem, tint: Color) -> some View {
        let isSelected = model.selection == .thread(thread.id)
        let quiet = max(0, -model.clock.days(to: thread.lastActivityAt))
        return Button {
            model.select(isSelected ? nil : .thread(thread.id))
        } label: {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text(thread.title).style(.body).lineLimit(1)
                    if let code = thread.codes.first { Text(code).style(.tiny, Palette.fainter) }
                }
                .frame(width: titleWidth - 14, alignment: .leading).padding(.trailing, 14)
                Canvas { context, size in draw(thread, tint: tint, quiet: quiet, in: &context, size: size) }
            }
            .padding(.horizontal, 6).frame(height: 32).contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle(isSelected: isSelected))
        .padding(.horizontal, -6)
        .contextMenu { ThreadMenu(thread: thread) }
        .accessibilityLabel("\(thread.title), \(thread.state.label), \(quiet)일째 새 글 없음")
    }

    private func draw(_ thread: ThreadItem, tint: Color, quiet: Int, in context: inout GraphicsContext, size: CGSize) {
        let y = size.height / 2
        let now = x(model.now, width: size.width)
        let first = x(thread.createdAt, width: size.width)
        let last = max(first, x(thread.lastActivityAt, width: size.width))
        context.fill(Path(CGRect(x: now, y: 0, width: 1, height: size.height)), with: .color(Palette.signal.opacity(0.35)))

        func line(_ from: Double, _ to: Double, _ style: StrokeStyle, _ color: Color) {
            guard to > from else { return }
            context.stroke(Path { $0.move(to: CGPoint(x: from, y: y)); $0.addLine(to: CGPoint(x: to, y: y)) }, with: .color(color), style: style)
        }
        line(first, last, StrokeStyle(lineWidth: 2.5, lineCap: .round), tint)
        // 마지막 글 뒤로 멈춰 있는 기간은 끊긴 실로 그린다.
        line(last, now, StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 5]), tint.opacity(0.7))

        for comment in model.index.comments[.thread(thread.id)] ?? [] where comment.origin == .slack && comment.createdAt >= start {
            let center = x(comment.createdAt, width: size.width)
            context.fill(Path(ellipseIn: CGRect(x: center - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(tint))
        }
        let isMine = thread.state == .myTurn
        let end = CGRect(x: now - 5.5, y: y - 5.5, width: 11, height: 11)
        context.fill(Path(ellipseIn: end.insetBy(dx: -2, dy: -2)), with: .color(Palette.canvas))
        if isMine {
            context.fill(Path(ellipseIn: end), with: .color(Palette.signal))
        } else if thread.state == .waiting {
            context.stroke(Path(ellipseIn: end.insetBy(dx: 1, dy: 1)), with: .color(tint), lineWidth: 2.2)
        } else {
            context.fill(Path(ellipseIn: end.insetBy(dx: 2.5, dy: 2.5)), with: .color(tint))
        }
        if let day = thread.followUpOn {
            // 오늘이거나 지난 날은 끝 매듭과 겹치지 않게 바로 옆에 둔다.
            let flag = max(x(day.addingTimeInterval(43_200), width: size.width), now + 18)
            context.draw(Text(Image(systemName: "flag.fill")).font(.system(size: 10)).foregroundStyle(tint), at: CGPoint(x: flag, y: y))
        }
        if quiet >= 2, now - last > 70 {
            let label = context.resolve(Text("\(quiet)일째 조용함").font(TextStyle.tiny.font).foregroundStyle(Palette.faint))
            let box = label.measure(in: size)
            let center = (last + now) / 2
            context.fill(Path(CGRect(x: center - box.width / 2 - 5, y: y - box.height / 2, width: box.width + 10, height: box.height)), with: .color(Palette.canvas))
            context.draw(label, at: CGPoint(x: center, y: y))
        }
    }
}
