import GadakCore
import SwiftUI

struct Sidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(spacing: 1) {
                        item(.today, "오늘", "sun.max", count: model.lateTasks.count + model.todayTasks.count)
                        item(.calendar, "캘린더", "calendar")
                        item(.threads, "스레드", "bubble.left.and.bubble.right", count: model.myTurnThreads.count, isUrgent: true)
                        item(.tasks, "할 일", "checkmark.square", count: model.mineOpen.count)
                        item(.comments, "댓글", "text.bubble", count: model.commentsForMe.count, isUrgent: true)
                        item(.files, "파일", "folder")
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text("프로젝트").style(.small, Palette.faint)
                            Spacer()
                            IconButton(name: "프로젝트 만들기", symbol: "plus") { model.overlay = .newProject }
                        }
                        .padding(.leading, 9)
                        if model.activeProjects.isEmpty { Text("+를 눌러 TF나 팀을 추가하세요").style(.small, Palette.fainter).padding(.horizontal, 9) }
                        ForEach(model.activeProjects) { projectItem($0) }
                    }
                }
                .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            MiniMonth(selected: model.screen == .calendar ? model.calendarDate : nil, marked: busyDays) { day in
                model.calendarDate = day
                model.screen = .calendar
            }
            .padding(.horizontal, 10).padding(.top, 8)
            SyncStatus().padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    /// 이번 달 앞뒤로 내 마감이 있는 날.
    private var busyDays: Set<Date> { Set(model.mineOpen.compactMap(\.dueAt).map { model.calendar.startOfDay(for: $0) }) }

    private func item(_ screen: Screen, _ title: String, _ symbol: String, count: Int = 0, isUrgent: Bool = false) -> some View {
        row(isOn: model.screen == screen) { model.screen = screen } content: {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(model.screen == screen ? Palette.accent : Palette.faint).frame(width: 20)
            Text(title).style(model.screen == screen ? .strong : .body)
            Spacer(minLength: 4)
            if count > 0 { Text("\(count)").style(.smallStrong, isUrgent ? Palette.signal : Palette.faint).monospacedDigit() }
        }
    }

    private func projectItem(_ project: Project) -> some View {
        let isOn = model.screen == .project(project.id)
        let turns = model.myTurnThreads.count { $0.projectID == project.id }
        return row(isOn: isOn) { model.screen = .project(project.id) } content: {
            Capsule().fill(project.dye.color).frame(width: 12, height: 4).frame(width: 20)
            Text(project.name).style(isOn ? .strong : .body).lineLimit(1)
            Spacer(minLength: 4)
            if turns > 0 { Text("\(turns)").style(.smallStrong, Palette.signal).monospacedDigit() }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let item = items.first, item.hasPrefix("task:"), model.index.tasks[String(item.dropFirst(5))] != nil else { return false }
            model.change("프로젝트 바꾸기") { $0.updateTask(String(item.dropFirst(5))) { $0.projectID = project.id } }
            return true
        }
        .contextMenu {
            Button("위로 옮기기") { move(project, by: -1) }.disabled(model.activeProjects.first?.id == project.id)
            Button("아래로 옮기기") { move(project, by: 1) }.disabled(model.activeProjects.last?.id == project.id)
        }
    }

    private func move(_ project: Project, by step: Int) {
        var order = model.activeProjects.map(\.id)
        guard let index = order.firstIndex(of: project.id), order.indices.contains(index + step) else { return }
        order.swapAt(index, index + step)
        model.change("순서 바꾸기") { data in for (position, id) in order.enumerated() { data.updateProject(id) { $0.sortOrder = position } } }
    }

    private func row<Content: View>(isOn: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            HStack(spacing: 7) { content() }.padding(.horizontal, 7).frame(height: 30).contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle(isSelected: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SyncStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 6) {
            switch model.slack.status {
            case .disconnected:
                SettingsLink { Label("슬랙 연결하기", systemImage: "link").labelStyle(TightLabelStyle()) }.buttonStyle(.plain)
            case .idle:
                Text(model.slack.lastSyncedAt.map { "슬랙 \(model.clock.time($0)) 동기화" } ?? "슬랙 연결됨").style(.small, Palette.faint)
                Spacer()
                IconButton(name: "지금 동기화", symbol: "arrow.clockwise") { Task { await model.syncSlack() } }
            case .syncing(let done, let total):
                ProgressView().controlSize(.mini)
                Text(total > 0 ? "스레드 \(done)/\(total) 가져오는 중" : "슬랙 확인하는 중").style(.small, Palette.faint).monospacedDigit()
            case .failed(let reason):
                Image(systemName: "exclamationmark.triangle").font(.system(size: 10)).foregroundStyle(Palette.signal)
                Text(reason).style(.small, Palette.signal).lineLimit(2).help(reason)
                Spacer()
                IconButton(name: "다시 시도", symbol: "arrow.clockwise") { model.retrySlack() }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 26)
    }
}
