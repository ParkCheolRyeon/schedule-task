import GadakCore
import SwiftUI

struct TodayScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(model.clock.fullDay(model.now)).style(.display)
                            Text(summary).style(.body, Palette.faint)
                        }
                        .padding(.horizontal, 10)
                        QuickAddField().padding(.horizontal, 10)
                        sections
                    }
                    .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 32)
                    .frame(maxWidth: 860, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if proxy.size.width > 700 {
                    VStack(alignment: .leading, spacing: 0) {
                        SectionTitle("시간표") { Button("캘린더 열기") { model.calendarDate = model.now; model.screen = .calendar }.buttonStyle(.plain).style(.smallStrong, Palette.accent) }
                            .padding(.leading, 14).padding(.trailing, 16).padding(.top, 16).padding(.bottom, 4)
                        TimeGrid(days: [model.calendar.startOfDay(for: model.now)], showsHeader: false).id(model.calendar.startOfDay(for: model.now)).padding(.trailing, 10)
                    }
                    .frame(width: min(330, proxy.size.width * 0.38))
                    .overlay(alignment: .leading) { Rectangle().fill(Palette.line).frame(width: 1) }
                }
            }
        }
    }

    /// 오늘을 한 문장으로.
    private var summary: String {
        let turns = model.myTurnThreads.count
        let late = model.lateTasks.count
        let due = model.todayTasks.count
        let next = model.entries(in: DateInterval(start: model.now, end: max(model.now, model.dayRange(model.now).end)))
            .first { entry in
                switch entry.source {
                case .event, .system: !entry.isAllDay && entry.start > model.now
                default: false
                }
            }
        var parts: [String] = []
        if turns > 0 { parts.append("내 차례 스레드 \(turns)개") }
        if late > 0 { parts.append("지난 마감 \(late)건") }
        if due > 0 { parts.append("오늘 할 일 \(due)건") }
        var text = parts.isEmpty ? "급한 일이 없습니다." : parts.joined(separator: ", ") + "이 있습니다."
        if let next { text += " 다음 일정은 \(model.clock.time(next.start)) \(next.title)입니다." }
        return text
    }

    @ViewBuilder private var sections: some View {
        let turns = model.myTurnThreads
        let late = model.lateTasks
        let today = model.todayTasks
        let follow = model.followUps
        let coming = model.comingTasks
        if turns.isEmpty, late.isEmpty, today.isEmpty, follow.isEmpty, coming.isEmpty {
            EmptyState(
                model.data.isEmpty ? "첫 할 일을 적어 보세요" : "오늘 챙길 일을 모두 마쳤습니다", symbol: "checkmark.circle",
                message: model.data.isEmpty ? "위 칸에 “내일 오후 3시 주간회의 1시간”처럼 말하듯 적으면 날짜와 시간을 알아서 넣습니다." : "새 일이 생기면 여기에 나타납니다.")
        }
        if !turns.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle("내 차례", count: turns.count).padding(.horizontal, 10)
                // 프로젝트마다 실을 따로 꿴다.
                ForEach(groups(of: turns), id: \.project?.id) { group in ThreadStrand(threads: group.threads, showsProject: true) }
            }
        }
        if !late.isEmpty { list("지난 마감", late) }
        if !today.isEmpty { list("오늘 할 일", today) }
        if !follow.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle("다시 확인할 스레드", count: follow.count).padding(.horizontal, 10)
                ForEach(groups(of: follow), id: \.project?.id) { group in ThreadStrand(threads: group.threads, showsProject: true) }
            }
        }
        if !coming.isEmpty { list("7일 안에 마감", coming) }
    }

    private func list(_ title: String, _ tasks: [TaskItem]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title, count: tasks.count).padding(.horizontal, 10)
            VStack(spacing: 0) { ForEach(tasks) { TaskRow(task: $0) } }
        }
    }

    private func groups(of threads: [ThreadItem]) -> [(project: Project?, threads: [ThreadItem])] {
        let order = model.activeProjects.map(\.id)
        return Dictionary(grouping: threads, by: \.projectID)
            .sorted { (order.firstIndex(of: $0.key ?? "") ?? .max) < (order.firstIndex(of: $1.key ?? "") ?? .max) }
            .map { (model.project($0.key), $0.value) }
    }
}
