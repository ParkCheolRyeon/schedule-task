import GadakCore
import SwiftUI

struct ThreadDetail: View {
    @Environment(AppModel.self) private var model
    var thread: ThreadItem

    var body: some View {
        let tint = model.project(thread.projectID).tint
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    CommitField(placeholder: "스레드 제목", text: thread.title, axis: .vertical) { value in
                        if !value.isEmpty { model.change("제목 바꾸기") { $0.updateThread(thread.id) { $0.title = value } } }
                    }
                    .style(.title)
                    FlowLayout(spacing: 6) {
                        ProjectMenu(selection: thread.projectID) { id in model.change("프로젝트 바꾸기") { $0.updateThread(thread.id) { $0.projectID = id } } }
                        ForEach(thread.codes, id: \.self) { CodeChip(code: $0) }
                    }
                }
                StatePicker(thread: thread)
                planning
                if !thread.summary.isEmpty {
                    Text(thread.summary).style(.body, Palette.faint).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                siblings
                LinkedTasks(threadID: thread.id, projectID: thread.projectID, codes: thread.codes)
                LinkedFiles(subject: .thread(thread.id), projectID: thread.projectID)
                conversation(tint)
            }
            .padding(18)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { Composer(subject: .thread(thread.id), thread: thread) }
        .id(thread.id)
    }

    private var planning: some View {
        VStack(alignment: .leading, spacing: 8) {
            if thread.state == .waiting {
                DetailLine("기다리는 사람") {
                    CommitField(placeholder: "이름", text: thread.waitingOn ?? "") { value in
                        model.change("기다리는 사람 바꾸기") { $0.updateThread(thread.id) { $0.waitingOn = value.isEmpty ? nil : value } }
                    }
                    .fieldBox()
                }
            }
            if thread.state != .done {
                DetailLine("다음 할 일") {
                    CommitField(placeholder: "이 스레드에서 다음에 할 일", text: thread.nextAction ?? "", axis: .vertical) { value in
                        model.change("다음 할 일 바꾸기") { $0.updateThread(thread.id) { $0.nextAction = value.isEmpty ? nil : value } }
                    }
                    .fieldBox()
                }
                DetailLine("다시 볼 날") {
                    DayPicker(date: thread.followUpOn) { day in model.change("확인할 날 정하기") { $0.updateThread(thread.id) { $0.followUpOn = day } } }
                }
            }
        }
    }

    @ViewBuilder private var siblings: some View {
        ForEach(model.siblings(of: thread), id: \.code) { group in
            VStack(alignment: .leading, spacing: 2) {
                SectionTitle("\(group.code) 다른 스레드", count: group.threads.count)
                ForEach(group.threads.prefix(4)) { other in
                    CompactLine(title: other.title, detail: model.clock.ago(other.lastActivityAt), isDone: other.state == .done) {
                        Knot(state: other.state, tint: model.project(other.projectID).tint)
                    } open: {
                        model.select(.thread(other.id))
                    }
                }
                if group.threads.count > 4 { HStack { CodeChip(code: group.code); Text("눌러서 모두 보기").style(.small, Palette.fainter) }.padding(.leading, 6).padding(.top, 2) }
            }
        }
    }

    @ViewBuilder private func conversation(_ tint: Color) -> some View {
        let shown = model.index.comments[.thread(thread.id)] ?? []
        let slack = shown.count { $0.origin == .slack }
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle("대화", count: thread.replyCount > 0 ? thread.replyCount : shown.count) {
                if let url = thread.permalink.flatMap(URL.init) { Link("슬랙에서 열기", destination: url).style(.smallStrong, Palette.accent) }
            }
            if thread.slackTS != nil, slack < thread.replyCount {
                Text("최근 글 \(slack)개만 들어 있습니다. 설정에서 슬랙을 연결하면 전체를 가져옵니다.").style(.small, Palette.fainter).padding(.bottom, 4)
            }
            if shown.isEmpty {
                Text("아직 글이 없습니다. 아래에 메모를 남겨 보세요.").style(.body, Palette.faint)
            } else {
                ConversationView(subject: .thread(thread.id), tint: tint)
            }
        }
    }
}

struct DetailLine<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).style(.small, Palette.faint).frame(width: 76, alignment: .leading)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 매듭 네 개로 상태를 바꾼다.
struct StatePicker: View {
    @Environment(AppModel.self) private var model
    var thread: ThreadItem

    var body: some View {
        let tint = model.project(thread.projectID).tint
        HStack(spacing: 0) {
            ForEach(ThreadState.allCases, id: \.self) { state in
                let isOn = thread.state == state
                Button {
                    withAnimation(.snappy(duration: 0.22)) { model.change("스레드 상태 바꾸기") { $0.passThread(thread.id, to: state, waitingOn: state == .waiting ? thread.waitingOn ?? guess : nil) } }
                } label: {
                    VStack(spacing: 5) {
                        Knot(state: state, tint: tint)
                        Text(state.label).style(isOn ? .smallStrong : .small, isOn ? (state == .myTurn ? Palette.signal : Palette.ink) : Palette.faint)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(isOn ? Palette.surface : .clear, in: .rect(cornerRadius: Radius.block))
                    .overlay { if isOn { RoundedRectangle(cornerRadius: Radius.block).strokeBorder(Palette.line) } }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .background(alignment: .top) { Rectangle().fill(tint.opacity(0.35)).frame(height: 2).padding(.horizontal, 40).offset(y: 16) }
        .padding(3)
        .background(Palette.sunken.opacity(0.6), in: .rect(cornerRadius: Radius.panel))
    }

    /// 마지막으로 말한 다른 사람을 기다리는 것으로 짐작한다.
    private var guess: String? { model.index.comments[.thread(thread.id)]?.last { !$0.isMine && $0.origin == .slack }?.authorName }
}

/// 자주 쓰는 날짜는 한 번에, 나머지는 달력으로 고른다.
struct DayPicker: View {
    @Environment(AppModel.self) private var model
    var date: Date?
    var choose: (Date?) -> Void
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "calendar").font(.system(size: 11)).foregroundStyle(Palette.faint)
                Text(date.map { model.clock.day($0) } ?? "날짜 정하기").style(.body, date == nil ? Palette.fainter : Palette.ink)
            }
            .padding(.horizontal, 9).frame(height: 28)
            .background(Palette.sunken, in: .rect(cornerRadius: Radius.block))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                FlowLayout(spacing: 6) {
                    ForEach(QuickDay.choices(model.clock), id: \.title) { choice in
                        Button(choice.title) { pick(choice.date) }.buttonStyle(SolidButtonStyle())
                    }
                }
                MiniMonth(selected: date) { pick($0) }
                if date != nil { Button("날짜 지우기") { pick(nil) }.buttonStyle(.plain).style(.smallStrong, Palette.signal) }
            }
            .padding(14)
            .frame(width: 260)
        }
    }

    private func pick(_ day: Date?) {
        isOpen = false
        choose(day)
    }
}

struct LinkedTasks: View {
    @Environment(AppModel.self) private var model
    var threadID: RecordID
    var projectID: RecordID?
    var codes: [String]
    @State private var title = ""

    var body: some View {
        let tasks = model.sorted(model.index.tasksByThread[threadID] ?? [])
        VStack(alignment: .leading, spacing: 2) {
            SectionTitle("할 일", count: tasks.isEmpty ? nil : tasks.count)
            ForEach(tasks) { task in
                CompactLine(title: task.title, detail: [task.isMine ? nil : task.ownerName, model.clock.due(task)].compactMap(\.self).joined(separator: ", "), isDone: task.isDone) {
                    CheckBox(isOn: task.isDone, tint: model.project(task.projectID).tint, size: 14) {
                        model.change("할 일 완료") { $0.updateTask(task.id) { $0.status = $0.isDone ? .todo : .done } }
                    }
                } open: {
                    model.select(.task(task.id))
                }
            }
            TextField("할 일 추가 (예: 금요일까지 시안 검토)", text: $title, prompt: .hint("할 일 추가 (예: 금요일까지 시안 검토)")).accessibilityLabel("할 일 추가 (예: 금요일까지 시안 검토)").fieldBox().onSubmit(add).padding(.top, 4)
        }
    }

    private func add() {
        let entry = QuickParser(calendar: model.calendar, now: model.now, projects: [], defaultEventMinutes: model.preferences.eventMinutes).parse(title)
        guard !entry.title.isEmpty else { return }
        let task = TaskItem(
            projectID: projectID, threadID: threadID, title: entry.title, codes: entry.codes.isEmpty ? codes : entry.codes,
            status: entry.ownerName == nil ? .todo : .waiting, priority: entry.priority, isImportant: entry.isImportant,
            ownerName: entry.ownerName ?? model.preferences.myName, isMine: entry.ownerName == nil, dueAt: entry.dueAt, dueHasTime: entry.startAt != nil,
            remindBefore: entry.remindBefore)
        model.change("할 일 추가") { $0.tasks.append(task) }
        title = ""
    }
}

struct LinkedFiles: View {
    @Environment(AppModel.self) private var model
    var subject: Subject
    var projectID: RecordID?
    @State private var isTargeted = false

    var body: some View {
        let files = model.index.files[subject] ?? []
        VStack(alignment: .leading, spacing: 2) {
            SectionTitle("파일", count: files.isEmpty ? nil : files.count) {
                IconButton(name: "파일 연결", symbol: "plus") { pick() }
            }
            ForEach(files) { file in
                HStack(spacing: 8) {
                    FileIcon(file: file, size: 18)
                    Button {
                        model.openFile(file)
                    } label: {
                        HStack {
                            Text(file.name).style(.body, file.isMissing ? Palette.fainter : Palette.ink).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 4)
                            Text(file.isMissing ? "찾을 수 없음" : file.isLocal ? model.clock.ago(file.modifiedAt) : "슬랙").style(.small, Palette.fainter).fixedSize()
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6).frame(height: 28).modifier(HoverFill())
                .contextMenu {
                    FileMenu(file: file)
                    Divider()
                    Button("연결 끊기") { model.change("파일 연결 끊기") { $0.unlink(file: file.id, from: subject) } }
                }
            }
            if files.isEmpty {
                Text(isTargeted ? "여기에 놓으면 연결됩니다" : "파일을 여기로 끌어다 놓으세요").style(.small, isTargeted ? Palette.accent : Palette.fainter)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background { RoundedRectangle(cornerRadius: Radius.block).strokeBorder(isTargeted ? Palette.accent : Palette.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
            }
        }
        .contentShape(.rect)
        .dropDestination(for: URL.self) { urls, _ in model.addFiles(urls.filter(\.isFileURL), projectID: projectID, to: subject) > 0 } isTargeted: { isTargeted = $0 }
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "연결"
        if panel.runModal() == .OK { model.addFiles(panel.urls, projectID: projectID, to: subject) }
    }
}
