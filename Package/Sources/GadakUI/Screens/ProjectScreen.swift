import GadakCore
import SwiftUI

/// 프로젝트 하나를 업무 코드별로 묶어 본다. 흩어진 스레드와 할 일이 코드 하나에 모인다.
struct ProjectScreen: View {
    @Environment(AppModel.self) private var model
    var project: Project
    @State private var isEditing = false
    @State private var showsClosed = false

    private struct Group: Identifiable {
        var id: String { code }
        var code: String
        var threads: [ThreadItem]
        var tasks: [TaskItem]
        var isOpen: Bool { threads.contains { $0.state != .done } || tasks.contains { !$0.isDone } }
        var isMine: Bool { threads.contains { $0.state == .myTurn } }
    }

    var body: some View {
        let groups = self.groups
        let open = groups.filter(\.isOpen)
        let closed = groups.filter { !$0.isOpen }
        VStack(spacing: 0) {
            ScreenHeader(title: project.name, subtitle: subtitle) {
                Button("프로젝트 고치기") { isEditing = true }.buttonStyle(SolidButtonStyle())
                    .popover(isPresented: $isEditing, arrowEdge: .bottom) { ProjectEditor(project: project) { isEditing = false } }
            }
            if groups.isEmpty {
                EmptyState("아직 비어 있습니다", symbol: "tray", message: "이 프로젝트에 할 일을 추가하거나, 프로젝트 고치기에서 슬랙 채널을 지정해 보세요.") {
                    Button("할 일 추가") { model.overlay = .quickAdd }.buttonStyle(SolidButtonStyle(kind: .primary))
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(open) { section($0) }
                        if !closed.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionTitle("끝난 코드", count: closed.count) {
                                    Button(showsClosed ? "접기" : "펼치기") { withAnimation(.snappy(duration: 0.2)) { showsClosed.toggle() } }.buttonStyle(.plain).style(.smallStrong, Palette.accent)
                                }
                                .padding(.horizontal, 10)
                                if showsClosed { FlowLayout(spacing: 6) { ForEach(closed.filter { !$0.code.isEmpty }) { CodeChip(code: $0.code) } }.padding(.horizontal, 10) }
                            }
                        }
                    }
                    .padding(.horizontal, 14).padding(.bottom, 28)
                    .frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func section(_ group: Group) -> some View {
        let threads = group.threads.filter { $0.state != .done }
        let doneThreads = group.threads.count - threads.count
        let tasks = group.tasks.filter { !$0.isDone }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if group.code.isEmpty { Text("코드 없음").style(.title, Palette.faint) } else { CodeTitle(code: group.code, color: project.dye.color) }
                if doneThreads > 0 { Text("끝난 스레드 \(doneThreads)개").style(.small, Palette.fainter) }
            }
            .padding(.horizontal, 10).padding(.bottom, 2)
            ForEach(tasks) { TaskRow(task: $0, showsProject: false) }
            ThreadStrand(threads: threads)
        }
        .environment(\.hiddenCode, group.code)
    }

    private var groups: [Group] {
        let threads = model.data.threads.filter { $0.projectID == project.id }
        let tasks = model.data.tasks.filter { $0.projectID == project.id }
        let codes = Set(threads.flatMap(\.codes) + tasks.flatMap(\.codes))
        var result = codes.map { code in
            Group(code: code, threads: model.sorted(threads.filter { $0.codes.contains(code) }), tasks: model.sorted(tasks.filter { $0.codes.contains(code) }))
        }
        result.sort {
            if $0.isMine != $1.isMine { return $0.isMine }
            return $0.code.localizedStandardCompare($1.code) == .orderedAscending
        }
        let plain = Group(code: "", threads: model.sorted(threads.filter(\.codes.isEmpty)), tasks: model.sorted(tasks.filter(\.codes.isEmpty)))
        return plain.threads.isEmpty && plain.tasks.isEmpty ? result : result + [plain]
    }

    private var subtitle: String {
        let threads = model.data.threads.filter { $0.projectID == project.id && $0.state != .done }
        let tasks = model.mineOpen.filter { $0.projectID == project.id }
        return "열린 스레드 \(threads.count)개, 내 할 일 \(tasks.count)개"
    }
}

/// 누르면 같은 코드의 모든 항목이 나오는 묶음 제목.
private struct CodeTitle: View {
    var code: String
    var color: Color
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: { Text(code).style(.title, color).contentShape(.rect) }
            .buttonStyle(.plain).help("\(code) 모아 보기")
            .popover(isPresented: $isOpen, arrowEdge: .bottom) { CodeCollection(code: code).frame(width: 380) }
    }
}

struct ProjectEditor: View {
    @Environment(AppModel.self) private var model
    var project: Project?
    var close: () -> Void
    @State private var name = ""
    @State private var dye = Dye.jjok
    @State private var channel = ""
    @State private var isConfirmingDelete = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(project == nil ? "새 프로젝트" : "프로젝트 고치기").style(.title)
            TextField("이름", text: $name, prompt: .hint("이름")).accessibilityLabel("이름").focused($isFocused).fieldBox(isFocused: isFocused)
            VStack(alignment: .leading, spacing: 6) {
                Text("실 색").style(.small, Palette.faint)
                HStack(spacing: 8) {
                    ForEach(Dye.allCases, id: \.self) { option in
                        Button { dye = option } label: {
                            VStack(spacing: 4) {
                                Circle().fill(option.color).frame(width: 22, height: 22).padding(3)
                                    .overlay { if dye == option { Circle().strokeBorder(option.color, lineWidth: 1.5) } }
                                Text(option.name).style(.tiny, dye == option ? Palette.ink : Palette.fainter)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(dye == option ? .isSelected : [])
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("슬랙 채널 ID").style(.small, Palette.faint)
                TextField("C로 시작하는 ID (선택)", text: $channel, prompt: .hint("C로 시작하는 ID (선택)")).accessibilityLabel("C로 시작하는 ID (선택)").fieldBox()
                Text(channelProblem ?? "슬랙에서 채널 이름을 누르면 정보 창 맨 아래에 있습니다.").style(.small, channelProblem == nil ? Palette.fainter : Palette.signal)
            }
            HStack {
                if project != nil { Button("삭제") { isConfirmingDelete = true }.buttonStyle(SolidButtonStyle(kind: .danger)) }
                Spacer()
                Button("취소", action: close).buttonStyle(SolidButtonStyle()).keyboardShortcut(.cancelAction)
                Button(project == nil ? "만들기" : "저장", action: save).buttonStyle(SolidButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
                    .disabled(trimmedName.isEmpty || channelProblem != nil)
            }
        }
        .padding(18)
        .frame(width: 360)
        .onAppear {
            name = project?.name ?? ""
            dye = project?.dye ?? Dye.allCases.first { dye in !model.activeProjects.contains { $0.dye == dye } } ?? .jjok
            channel = project?.slackChannelID ?? ""
        }
        .task { isFocused = true }
        .confirmationDialog("\(project?.name ?? "") 프로젝트를 삭제할까요?", isPresented: $isConfirmingDelete) {
            Button("프로젝트 삭제", role: .destructive) {
                close()
                if let project { model.change("프로젝트 삭제") { $0.deleteProject(project.id) } }
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("안에 있던 스레드, 할 일, 파일은 지워지지 않고 ‘프로젝트 없음’으로 옮겨집니다.")
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedChannel: String { channel.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var channelProblem: String? {
        guard !trimmedChannel.isEmpty else { return nil }
        if trimmedChannel.wholeMatch(of: /[CG][A-Z0-9]{7,}/) == nil { return "채널 ID는 C나 G로 시작하는 영문 대문자와 숫자입니다." }
        if let other = model.data.projects.first(where: { $0.slackChannelID == trimmedChannel && $0.id != project?.id }) { return "이미 ‘\(other.name)’에서 쓰는 채널입니다." }
        return nil
    }

    private func save() {
        guard !trimmedName.isEmpty, channelProblem == nil else { return }
        close()
        let channelID = trimmedChannel.isEmpty ? nil : trimmedChannel
        if let project {
            model.change("프로젝트 고치기") {
                $0.updateProject(project.id) {
                    $0.name = trimmedName
                    $0.dye = dye
                    $0.slackChannelID = channelID
                }
            }
        } else {
            let created = Project(name: trimmedName, dye: dye, slackChannelID: channelID, sortOrder: (model.data.projects.map(\.sortOrder).max() ?? 0) + 1)
            model.change("프로젝트 만들기") { $0.projects.append(created) }
            model.screen = .project(created.id)
        }
        if channelID != nil, channelID != project?.slackChannelID { Task { await model.syncSlack() } }
    }
}
