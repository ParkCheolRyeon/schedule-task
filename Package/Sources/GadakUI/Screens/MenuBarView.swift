import GadakCore
import SwiftUI

/// 메뉴 막대에서 여는 작은 창. 오늘 남은 일과 내 차례만 보여 준다.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private static let limit = 5

    var body: some View {
        let turns = model.myTurnThreads
        let tasks = model.lateTasks + model.todayTasks
        let events = upcoming
        VStack(alignment: .leading, spacing: 14) {
            Text(model.clock.fullDay(model.now)).style(.title)
            QuickAddField()
            if turns.isEmpty, tasks.isEmpty, events.isEmpty { Text("오늘 남은 일이 없습니다.").style(.body, Palette.faint).padding(.vertical, 6) }
            if !events.isEmpty {
                section("다음 일정", events.count) {
                    ForEach(events.prefix(Self.limit)) { entry in
                        CompactLine(title: entry.title, detail: model.clock.time(entry.start)) { Circle().fill(entry.tint).frame(width: 7, height: 7) } open: {
                            leave()
                            model.calendarDate = entry.start
                            model.screen = .calendar
                        }
                    }
                }
            }
            if !turns.isEmpty {
                section("내 차례", turns.count) {
                    ForEach(turns.prefix(Self.limit)) { thread in
                        CompactLine(title: thread.title, detail: model.clock.ago(thread.lastActivityAt)) { Knot(state: thread.state, tint: model.project(thread.projectID).tint) } open: {
                            leave()
                            model.open(.thread(thread.id))
                        }
                    }
                }
            }
            if !tasks.isEmpty {
                section("오늘까지", tasks.count) {
                    ForEach(tasks.prefix(Self.limit)) { task in
                        CompactLine(title: task.title, detail: model.clock.due(task) ?? "") {
                            CheckBox(isOn: task.isDone, tint: model.isLate(task) ? Palette.signal : model.project(task.projectID).tint, size: 13) { model.change("할 일 완료") { $0.updateTask(task.id) { $0.status = .done } } }
                        } open: {
                            leave()
                            model.open(.task(task.id))
                        }
                    }
                }
            }
            HStack {
                Button("가닥 열기") { leave() }.buttonStyle(SolidButtonStyle())
                Spacer()
                Button("종료") { NSApp.terminate(nil) }.buttonStyle(.plain).style(.small, Palette.faint)
            }
        }
        .padding(16)
        .frame(width: 340)
        .background(Palette.canvas)
    }

    private var upcoming: [CalendarEntry] {
        model.entries(in: model.dayRange(model.now)).filter { entry in
            switch entry.source {
            case .event, .system: !entry.isAllDay && entry.end > model.now
            default: false
            }
        }
    }

    private func leave() {
        dismiss()
        model.showMainWindow?()
    }

    private func section<Content: View>(_ title: String, _ count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(title) \(count)").style(.smallStrong, Palette.faint)
            content()
        }
    }
}
