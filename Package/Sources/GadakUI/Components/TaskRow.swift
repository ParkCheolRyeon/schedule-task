import GadakCore
import SwiftUI

/// 할 일 체크 칸. 스레드 매듭(원)과 헷갈리지 않게 네모로 그린다.
struct CheckBox: View {
    var isOn: Bool
    var tint: Color
    var size: CGFloat = 16
    var toggle: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: toggle) {
            RoundedRectangle(cornerRadius: size * 0.28)
                .fill(isOn ? tint : isHovering ? tint.opacity(0.15) : .clear)
                .strokeBorder(isOn ? .clear : tint.opacity(0.75), lineWidth: 1.6)
                .frame(width: size, height: size)
                .overlay {
                    if isOn { Image(systemName: "checkmark").font(.system(size: size * 0.56, weight: .heavy)).foregroundStyle(Palette.surface).transition(.scale(scale: 0.4)) }
                }
                .contentShape(.rect.inset(by: -5))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(isOn ? "완료됨" : "완료하기")
    }
}

struct TaskRow: View {
    @Environment(AppModel.self) private var model
    var task: TaskItem
    var showsProject = true

    var body: some View {
        let project = model.project(task.projectID)
        let isSelected = model.selection == .task(task.id)
        HStack(alignment: .top, spacing: 10) {
            CheckBox(isOn: task.isDone, tint: project.tint) { toggle() }.padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if task.isImportant { ImportantMark() }
                    Text(task.title).style(.strong, task.isDone ? Palette.fainter : Palette.ink).strikethrough(task.isDone, color: Palette.fainter).lineLimit(2)
                    Spacer(minLength: 6)
                    DueLabel(task: task)
                }
                TaskMeta(task: task, showsProject: showsProject)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .contentShape(.rect)
        .background(isSelected ? Palette.selected : .clear, in: .rect(cornerRadius: Radius.block))
        .modifier(HoverFill(isEnabled: !isSelected))
        .onTapGesture { model.select(isSelected ? nil : .task(task.id)) }
        .draggable("task:\(task.id)")
        .contextMenu { TaskMenu(task: task) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.select(.task(task.id)) }
    }

    private func toggle() {
        withAnimation(.snappy(duration: 0.25)) {
            model.change(task.isDone ? "완료 취소" : "할 일 완료") { $0.updateTask(task.id) { $0.status = $0.isDone ? .todo : .done } }
        }
    }
}

struct HoverFill: ViewModifier {
    var isEnabled = true
    @State private var isHovering = false
    func body(content: Content) -> some View {
        content.background(isHovering && isEnabled ? Palette.hover : .clear, in: .rect(cornerRadius: Radius.block)).onHover { isHovering = $0 }
    }
}

struct DueLabel: View {
    @Environment(AppModel.self) private var model
    var task: TaskItem

    var body: some View {
        if let text = model.clock.due(task) {
            let isLate = model.isLate(task)
            Text(text).style(isLate ? .smallStrong : .small, isLate ? Palette.signal : Palette.faint).monospacedDigit().fixedSize()
        }
    }
}

struct TaskMeta: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hiddenCode) private var hiddenCode
    @Environment(\.hidesStatus) private var hidesStatus
    var task: TaskItem
    var showsProject = true

    var body: some View {
        let project = model.project(task.projectID)
        let codes = task.codes.filter { $0 != hiddenCode }
        let steps = model.index.checklist[task.id] ?? []
        let memos = model.index.comments[.task(task.id)]?.count ?? 0
        let slips = task.dueHistory.count
        let isDoing = task.status == .doing && !hidesStatus
        let isEmpty = (project == nil || !showsProject) && codes.isEmpty && task.isMine && steps.isEmpty && memos == 0 && slips == 0 && task.priority < .high && !isDoing
        if !isEmpty {
            FlowLayout(spacing: 6) {
                if showsProject, let project { Text(project.name).style(.small, project.dye.color).lineLimit(1) }
                ForEach(codes.prefix(3), id: \.self) { CodeChip(code: $0) }
                if !task.isMine, !task.ownerName.isEmpty { Label(task.ownerName, systemImage: "person").labelStyle(TightLabelStyle()) }
                if isDoing { Label("진행 중", systemImage: "circle.lefthalf.filled").labelStyle(TightLabelStyle()) }
                if task.priority == .high { Label("우선순위 높음", systemImage: "arrow.up").labelStyle(TightLabelStyle(color: Palette.ink)) }
                if !steps.isEmpty { Label("\(steps.count(where: \.isDone))/\(steps.count)", systemImage: "checklist").labelStyle(TightLabelStyle()) }
                if memos > 0 { Label("\(memos)", systemImage: "text.bubble").labelStyle(TightLabelStyle()) }
                if slips > 0 { Label("마감 \(slips)번 바뀜", systemImage: "arrow.uturn.right").labelStyle(TightLabelStyle()) }
            }
        }
    }
}

struct TaskMenu: View {
    @Environment(AppModel.self) private var model
    var task: TaskItem

    var body: some View {
        ForEach(TaskStatus.allCases, id: \.self) { status in
            Button(status.label) { model.change("상태 바꾸기") { $0.updateTask(task.id) { $0.status = status } } }.disabled(task.status == status)
        }
        Divider()
        Button(task.isImportant ? "중요 표시 빼기" : "중요 표시") { model.change("중요 표시") { $0.updateTask(task.id) { $0.isImportant.toggle() } } }
        Menu("마감") {
            ForEach(QuickDay.choices(model.clock), id: \.title) { choice in
                Button(choice.title) { model.setDue(task, day: choice.date) }
            }
            if task.dueAt != nil { Button("마감 지우기") { model.change("마감 지우기") { $0.updateTask(task.id) { $0.dueAt = nil } } } }
        }
        Divider()
        Button("할 일 삭제", role: .destructive) { model.change("할 일 삭제") { $0.deleteTask(task.id) } }
    }
}

extension AppModel {
    /// 날짜만 바꾸고 정해 둔 시각은 유지한다.
    func setDue(_ task: TaskItem, day: Date) {
        change("마감 바꾸기") { data in
            data.updateTask(task.id) { item in
                guard item.dueHasTime, let due = item.dueAt else {
                    item.dueAt = day
                    return
                }
                let time = calendar.dateComponents([.hour, .minute], from: due)
                item.dueAt = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day)
            }
        }
    }
}

/// 같은 업무 코드에 묶인 모든 것.
struct CodeCollection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var code: String

    var body: some View {
        let threads = model.sorted(model.index.threadsByCode[code] ?? []).sorted { ($0.state == .done ? 1 : 0) < ($1.state == .done ? 1 : 0) }
        let tasks = model.sorted(model.index.tasksByCode[code] ?? [])
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(code).style(.title)
                    Spacer()
                    Text("스레드 \(threads.count)개, 할 일 \(tasks.count)개").style(.small, Palette.faint)
                }
                if !tasks.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(tasks) { task in
                            CompactLine(title: task.title, detail: model.clock.due(task) ?? task.status.label, isDone: task.isDone) {
                                CheckBox(isOn: task.isDone, tint: model.project(task.projectID).tint, size: 13) {
                                    model.change("할 일 완료") { $0.updateTask(task.id) { $0.status = $0.isDone ? .todo : .done } }
                                }
                            } open: {
                                dismiss()
                                model.open(.task(task.id))
                            }
                        }
                    }
                }
                if !threads.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(threads) { thread in
                            CompactLine(title: thread.title, detail: model.clock.ago(thread.lastActivityAt), isDone: thread.state == .done) {
                                Knot(state: thread.state, tint: model.project(thread.projectID).tint)
                            } open: {
                                dismiss()
                                model.open(.thread(thread.id))
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .frame(maxHeight: 460)
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// 관련 항목을 짧게 보여 주는 한 줄.
struct CompactLine<Mark: View>: View {
    var title: String
    var detail: String
    var isDone = false
    @ViewBuilder var mark: Mark
    var open: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            mark.frame(width: 16)
            Button(action: open) {
                HStack(spacing: 8) {
                    Text(title).style(.body, isDone ? Palette.fainter : Palette.ink).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(detail).style(.small, Palette.fainter).fixedSize()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .modifier(HoverFill())
    }
}
