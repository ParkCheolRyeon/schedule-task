import GadakCore
import SwiftUI

struct TasksScreen: View {
    @Environment(AppModel.self) private var model
    @AppStorage("tasksMode") private var mode = Mode.list
    @AppStorage("tasksGrouping") private var grouping = Grouping.date
    @State private var scope = Scope.mine
    @State private var query = ""

    enum Mode: String { case list, board }
    enum Grouping: String { case date, project, code }
    enum Scope { case mine, important, others }

    var body: some View {
        let tasks = self.tasks
        VStack(spacing: 0) {
            ScreenHeader(title: "할 일", subtitle: subtitle) {
                TextField("거르기", text: $query, prompt: .hint("거르기")).accessibilityLabel("거르기").fieldBox().frame(width: 130)
                SegmentPicker(selection: $scope, options: [(.mine, "내 할 일"), (.important, "중요"), (.others, "기다리는 것")])
                if mode == .list {
                    Picker("묶기", selection: $grouping) {
                        Text("날짜별").tag(Grouping.date)
                        Text("프로젝트별").tag(Grouping.project)
                        Text("코드별").tag(Grouping.code)
                    }
                    .labelsHidden().fixedSize()
                }
                SegmentPicker(selection: $mode, options: [(.list, "목록"), (.board, "보드")])
            }
            if tasks.isEmpty {
                EmptyState(emptyTitle, symbol: "checklist", message: emptyMessage) {
                    Button("할 일 추가") { model.overlay = .quickAdd }.buttonStyle(SolidButtonStyle(kind: .primary))
                    Button("공지 글에서 가져오기") { model.overlay = .importMessage }.buttonStyle(SolidButtonStyle())
                }
            } else if mode == .list {
                TaskList(tasks: tasks, grouping: grouping)
            } else {
                TaskBoard(tasks: tasks)
            }
        }
    }

    private var tasks: [TaskItem] {
        let words = query.lowercased().split(separator: " ")
        return model.data.tasks.filter { task in
            let isInScope = switch scope {
            case .mine: task.isMine
            case .important: task.isMine && (task.isImportant || task.priority == .high)
            case .others: !task.isMine
            }
            guard isInScope else { return false }
            let text = ([task.title, task.notes, task.ownerName] + task.codes).joined(separator: " ").lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    private var subtitle: String {
        let open = model.mineOpen
        let late = open.count { model.isLate($0) }
        return late > 0 ? "남은 할 일 \(open.count)개, 마감이 지난 것 \(late)개" : "남은 할 일 \(open.count)개"
    }

    private var emptyTitle: String {
        if !query.isEmpty { return "맞는 할 일이 없습니다" }
        return switch scope {
        case .mine: "할 일이 없습니다"
        case .important: "중요한 할 일이 없습니다"
        case .others: "기다리는 것이 없습니다"
        }
    }

    private var emptyMessage: String {
        switch scope {
        case .mine: "⌘N을 눌러 한 줄로 적거나, 긴 공지 글을 붙여 넣어 내 몫만 가져오세요."
        case .important: "할 일에 별표를 달거나 우선순위를 높음으로 정하면 여기에 모입니다."
        case .others: "“@이름 자료 전달 금요일”처럼 적으면 다른 사람에게서 받을 것을 챙길 수 있습니다."
        }
    }
}

private struct TaskList: View {
    @Environment(AppModel.self) private var model
    var tasks: [TaskItem]
    var grouping: TasksScreen.Grouping
    @State private var showsDone = false

    private static let doneLimit = 60

    var body: some View {
        let open = tasks.filter { !$0.isDone }
        let done = tasks.filter(\.isDone).sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                ForEach(groups(open), id: \.title) { group in
                    VStack(alignment: .leading, spacing: 2) {
                        SectionTitle(group.title, count: group.tasks.count).padding(.horizontal, 10)
                        ForEach(group.tasks) { TaskRow(task: $0, showsProject: grouping != .project) }
                    }
                }
                if !done.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        SectionTitle("완료", count: done.count) {
                            Button(showsDone ? "접기" : "펼치기") { withAnimation(.snappy(duration: 0.2)) { showsDone.toggle() } }.buttonStyle(.plain).style(.smallStrong, Palette.accent)
                        }
                        .padding(.horizontal, 10)
                        if showsDone {
                            ForEach(done.prefix(Self.doneLimit)) { TaskRow(task: $0) }
                            if done.count > Self.doneLimit { Text("최근 \(Self.doneLimit)개만 보입니다.").style(.small, Palette.fainter).padding(.horizontal, 10) }
                        }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 28)
            .frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func groups(_ tasks: [TaskItem]) -> [(title: String, tasks: [TaskItem])] {
        let sorted = model.sorted(tasks)
        switch grouping {
        case .date:
            func bucket(_ task: TaskItem) -> Int {
                guard let due = task.dueAt else { return 6 }
                let days = model.clock.days(to: due)
                if days < 0 { return 0 }
                if days <= 1 { return days + 1 }
                let nextWeek = CalendarLayout.weekStart(of: model.now, calendar: model.calendar).addingTimeInterval(7 * 86_400)
                if due < nextWeek { return 3 }
                return due < nextWeek.addingTimeInterval(7 * 86_400) ? 4 : 5
            }
            let titles = ["지남", "오늘", "내일", "이번 주", "다음 주", "그 뒤", "날짜 없음"]
            let grouped = Dictionary(grouping: sorted, by: bucket)
            return titles.indices.compactMap { index in grouped[index].map { (titles[index], $0) } }
        case .project:
            let grouped = Dictionary(grouping: sorted, by: \.projectID)
            let projects: [(String, [TaskItem])] = model.data.projects.compactMap { project in grouped[project.id].map { (project.name, $0) } }
            return projects + (grouped[nil].map { [("프로젝트 없음", $0)] } ?? [])
        case .code:
            // 코드가 여러 개인 할 일은 첫 코드 아래에 한 번만 놓는다.
            let grouped = Dictionary(grouping: sorted) { $0.codes.first ?? "" }
            return grouped.keys.sorted { $0.isEmpty != $1.isEmpty ? !$0.isEmpty : $0.localizedStandardCompare($1) == .orderedAscending }
                .map { ($0.isEmpty ? "코드 없음" : $0, grouped[$0]!) }
        }
    }
}

private struct TaskBoard: View {
    @Environment(AppModel.self) private var model
    var tasks: [TaskItem]
    @State private var target: TaskStatus?

    private static let doneLimit = 30

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(TaskStatus.allCases, id: \.self) { status in
                let all = status == .done
                    ? tasks.filter(\.isDone).sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) } : model.sorted(tasks.filter { $0.status == status })
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(status.label, count: all.count).padding(.horizontal, 6)
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(all.prefix(status == .done ? Self.doneLimit : all.count)) { task in
                                TaskRow(task: task)
                                    .background(Palette.surface, in: .rect(cornerRadius: Radius.block))
                                    .overlay { RoundedRectangle(cornerRadius: Radius.block).strokeBorder(Palette.line) }
                            }
                            if status == .done, all.count > Self.doneLimit { Text("최근 \(Self.doneLimit)개만 보입니다.").style(.small, Palette.fainter).padding(6) }
                        }
                        .padding(1)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(target == status ? Palette.selected : Palette.sunken.opacity(0.6), in: .rect(cornerRadius: Radius.panel))
                .dropDestination(for: String.self) { items, _ in
                    guard let item = items.first, item.hasPrefix("task:") else { return false }
                    let id = String(item.dropFirst(5))
                    guard model.index.tasks[id] != nil else { return false }
                    withAnimation(.snappy(duration: 0.25)) { model.change("상태 바꾸기") { $0.updateTask(id) { $0.status = status } } }
                    return true
                } isTargeted: { isOn in
                    if isOn { target = status } else if target == status { target = nil }
                }
            }
        }
        .environment(\.hidesStatus, true)
        .padding(.horizontal, 20).padding(.bottom, 20)
    }
}
