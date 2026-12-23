import GadakCore
import SwiftUI

struct TaskDetail: View {
    @Environment(AppModel.self) private var model
    var task: TaskItem
    @State private var step = ""

    var body: some View {
        let tint = model.project(task.projectID).tint
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    CheckBox(isOn: task.isDone, tint: tint, size: 18) { edit(task.isDone ? "완료 취소" : "할 일 완료") { $0.status = $0.isDone ? .todo : .done } }
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    CommitField(placeholder: "할 일", text: task.title, axis: .vertical) { value in
                        if !value.isEmpty { edit("제목 바꾸기") { $0.title = value } }
                    }
                    .style(.title)
                }
                FlowLayout(spacing: 6) {
                    ProjectMenu(selection: task.projectID) { id in edit("프로젝트 바꾸기") { $0.projectID = id } }
                    ForEach(task.codes, id: \.self) { CodeChip(code: $0) }
                }
                fields
                if let thread = task.threadID.flatMap({ model.index.threads[$0] }) {
                    VStack(alignment: .leading, spacing: 2) {
                        SectionTitle("관련 스레드")
                        CompactLine(title: thread.title, detail: model.clock.ago(thread.lastActivityAt), isDone: thread.state == .done) {
                            Knot(state: thread.state, tint: model.project(thread.projectID).tint)
                        } open: {
                            model.select(.thread(thread.id))
                        }
                    }
                }
                checklist(tint)
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle("설명")
                    CommitField(placeholder: "자세한 내용", text: task.notes, axis: .vertical) { value in edit("설명 바꾸기") { $0.notes = value } }
                        .lineSpacing(4).fieldBox()
                }
                history
                LinkedFiles(subject: .task(task.id), projectID: task.projectID)
                if !(model.index.comments[.task(task.id)] ?? []).isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionTitle("메모")
                        ConversationView(subject: .task(task.id), tint: tint)
                    }
                }
            }
            .padding(18)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { Composer(subject: .task(task.id)) }
        .id(task.id)
    }

    private func edit(_ name: String, _ change: (inout TaskItem) -> Void) { model.change(name) { $0.updateTask(task.id, change) } }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 8) {
            DetailLine("상태") {
                SegmentPicker(
                    selection: Binding(get: { task.status }, set: { status in edit("상태 바꾸기") { $0.status = status } }),
                    options: TaskStatus.allCases.map { ($0, $0.label) })
            }
            DetailLine("마감") {
                HStack(spacing: 6) {
                    DayPicker(date: task.dueAt) { day in
                        if let day { model.setDue(task, day: day) } else { edit("마감 지우기") { $0.dueAt = nil } }
                    }
                    if let due = task.dueAt {
                        if task.dueHasTime {
                            DatePicker("시각", selection: Binding(get: { due }, set: { date in edit("마감 시각 바꾸기") { $0.dueAt = date } }), displayedComponents: .hourAndMinute)
                                .labelsHidden().fixedSize()
                            IconButton(name: "시각 빼기", symbol: "xmark") {
                                edit("마감 시각 빼기") {
                                    $0.dueAt = model.calendar.startOfDay(for: due)
                                    $0.dueHasTime = false
                                }
                            }
                        } else {
                            Button("시각 넣기") {
                                edit("마감 시각 넣기") {
                                    $0.dueAt = model.calendar.date(bySettingHour: model.preferences.workdayEnd, minute: 0, second: 0, of: due)
                                    $0.dueHasTime = true
                                }
                            }
                            .buttonStyle(.plain).style(.smallStrong, Palette.accent)
                        }
                    }
                }
            }
            if task.dueHasTime {
                DetailLine("알림") { ReminderPicker(leads: task.remindBefore, fallback: model.preferences.taskLead) { leads in edit("알림 바꾸기") { $0.remindBefore = leads } } }
            }
            DetailLine("작업 시간") {
                if let start = task.plannedStartAt {
                    HStack(spacing: 6) {
                        Text("\(model.clock.moment(start))부터 \(model.clock.duration(task.plannedMinutes))").style(.body)
                        IconButton(name: "작업 시간 빼기", symbol: "xmark") { edit("작업 시간 빼기") { $0.plannedStartAt = nil } }
                    }
                } else {
                    Text("캘린더로 끌어다 놓으면 시간이 잡힙니다").style(.small, Palette.fainter)
                }
            }
            DetailLine("담당") {
                CommitField(placeholder: "나", text: task.isMine ? "" : task.ownerName) { value in
                    edit("담당자 바꾸기") {
                        $0.isMine = value.isEmpty || value == model.preferences.myName
                        $0.ownerName = $0.isMine ? model.preferences.myName : value
                    }
                }
                .fieldBox()
            }
            DetailLine("우선순위") {
                HStack(spacing: 8) {
                    SegmentPicker(
                        selection: Binding(get: { task.priority }, set: { value in edit("우선순위 바꾸기") { $0.priority = value } }),
                        options: Priority.allCases.map { ($0, $0.label) })
                    IconButton(name: task.isImportant ? "중요 표시 빼기" : "중요 표시", symbol: task.isImportant ? "star.fill" : "star", color: task.isImportant ? Dye.chija.color : Palette.faint) {
                        edit("중요 표시") { $0.isImportant.toggle() }
                    }
                }
            }
        }
    }

    private func checklist(_ tint: Color) -> some View {
        let items = model.index.checklist[task.id] ?? []
        return VStack(alignment: .leading, spacing: 2) {
            SectionTitle("세부 단계", count: items.isEmpty ? nil : items.count)
            ForEach(items) { item in
                HStack(spacing: 8) {
                    CheckBox(isOn: item.isDone, tint: tint, size: 14) { model.change("단계 완료") { $0.updateChecklist(item.id) { $0.isDone.toggle() } } }
                    CommitField(placeholder: "단계", text: item.title) { value in
                        model.change("단계 바꾸기") { data in
                            if value.isEmpty { data.checklist.removeAll { $0.id == item.id } } else { data.updateChecklist(item.id) { $0.title = value } }
                        }
                    }
                    .style(.body, item.isDone ? Palette.fainter : Palette.ink)
                    IconButton(name: "단계 지우기", symbol: "xmark", color: Palette.fainter) { model.change("단계 지우기") { data in data.checklist.removeAll { $0.id == item.id } } }
                }
                .padding(.leading, 6).frame(height: 28)
            }
            TextField("단계 추가", text: $step, prompt: .hint("단계 추가")).accessibilityLabel("단계 추가").fieldBox().padding(.top, 4)
                .onSubmit {
                    let title = step.trimmingCharacters(in: .whitespaces)
                    guard !title.isEmpty else { return }
                    model.change("단계 추가") { $0.checklist.append(ChecklistItem(taskID: task.id, title: title, sortOrder: (items.last?.sortOrder ?? 0) + 1)) }
                    step = ""
                }
        }
    }

    /// 마감이 언제 어떻게 바뀌어 왔는지.
    @ViewBuilder private var history: some View {
        if !task.dueHistory.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle("마감이 바뀐 기록", count: task.dueHistory.count)
                ForEach(Array(task.dueHistory.enumerated()), id: \.offset) { _, change in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(change.from.map { model.clock.shortDay($0) } ?? "없음").style(.body, Palette.fainter).strikethrough()
                        Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.fainter)
                        Text(change.to.map { model.clock.shortDay($0) } ?? "없음").style(.strong)
                        Text(change.reason.isEmpty ? "\(model.clock.shortDay(change.at))에 바꿈" : change.reason).style(.small, Palette.faint).lineLimit(2)
                    }
                    .monospacedDigit()
                }
            }
        }
    }
}

/// 몇 분 전에 알릴지 여러 개 고른다. 비어 있으면 설정의 기본값을 쓴다.
struct ReminderPicker: View {
    @Environment(AppModel.self) private var model
    var leads: [Int]
    var fallback: Int
    var choose: ([Int]) -> Void

    private static let options = [0, 5, 10, 30, 60, 120, 1440, 2880]

    var body: some View {
        Menu {
            ForEach(Array(Set(Self.options + leads)).sorted(), id: \.self) { lead in
                Toggle(model.clock.lead(lead), isOn: Binding(get: { leads.contains(lead) }, set: { isOn in choose((isOn ? leads + [lead] : leads.filter { $0 != lead }).sorted()) }))
            }
            Divider()
            Button("기본값 쓰기") { choose([]) }
        } label: {
            HStack(spacing: 6) {
                Text(title).style(.body)
                MenuChevron()
            }
            .contentShape(.rect)
        }
        .plainMenu()
    }

    private var title: String {
        if !leads.isEmpty { return leads.map { model.clock.lead($0) }.joined(separator: ", ") }
        return fallback < 0 ? "알리지 않음" : "\(model.clock.lead(fallback)) (기본값)"
    }
}
