import GadakCore
import SwiftUI

struct CalendarScreen: View {
    @Environment(AppModel.self) private var model
    @AppStorage("calendarMode") private var mode = Mode.week
    @AppStorage("calendarShowsTray") private var showsTray = true

    enum Mode: String { case month, week, day }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: title) {
                HStack(spacing: 2) {
                    IconButton(name: "이전", symbol: "chevron.left") { step(-1) }
                    Button("오늘") { model.calendarDate = model.now }.buttonStyle(SolidButtonStyle())
                    IconButton(name: "다음", symbol: "chevron.right") { step(1) }
                }
                SegmentPicker(selection: $mode, options: [(.month, "월"), (.week, "주"), (.day, "일")])
                IconButton(name: showsTray ? "날짜 없는 할 일 숨기기" : "날짜 없는 할 일 보기", symbol: "tray", color: showsTray ? Palette.accent : Palette.faint) {
                    withAnimation(.snappy(duration: 0.2)) { showsTray.toggle() }
                }
            }
            if model.calendars.access != .granted { CalendarAccessBanner() }
            HStack(spacing: 0) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.leading, mode == .month ? 16 : 8).padding(.trailing, 12).padding(.bottom, 12)
                if showsTray { TaskTray().frame(width: 220).transition(.move(edge: .trailing)) }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch mode {
        case .month: MonthView(date: model.calendarDate, openDay: openDay)
        case .week: TimeGrid(days: weekDays, openDay: openDay).id(weekDays[0])
        case .day: TimeGrid(days: [model.calendar.startOfDay(for: model.calendarDate)]).id(model.calendar.startOfDay(for: model.calendarDate))
        }
    }

    private var weekDays: [Date] {
        let start = CalendarLayout.weekStart(of: model.calendarDate, calendar: model.calendar)
        return (0..<7).compactMap { model.calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private var title: String { mode == .day ? model.clock.fullDay(model.calendarDate) : model.clock.month(model.calendarDate) }

    private func openDay(_ day: Date) {
        model.calendarDate = day
        mode = .day
    }

    private func step(_ direction: Int) {
        let component: Calendar.Component = switch mode { case .month: .month; case .week: .weekOfYear; case .day: .day }
        model.calendarDate = model.calendar.date(byAdding: component, value: direction, to: model.calendarDate) ?? model.calendarDate
    }
}

/// 맥 캘린더를 아직 연결하지 않았을 때의 안내.
struct CalendarAccessBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar.badge.plus").foregroundStyle(Palette.accent)
            Text(model.calendars.access == .denied ? "캘린더 접근이 꺼져 있습니다. 시스템 설정에서 가닥을 허용해 주세요." : "맥 캘린더와 Google 캘린더 일정을 함께 볼 수 있습니다.").style(.body)
            Spacer()
            if model.calendars.access == .denied {
                Button("시스템 설정 열기") { CalendarService.openPrivacySettings() }.buttonStyle(SolidButtonStyle())
            } else {
                Button("캘린더 연결") { Task { await model.calendars.requestAccess() } }.buttonStyle(SolidButtonStyle(kind: .primary))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.panel))
        .overlay { RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.line) }
        .padding(.horizontal, 24).padding(.bottom, 12)
    }
}

/// 날짜가 없는 할 일. 캘린더로 끌어다 놓아 시간을 잡는다.
private struct TaskTray: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let tasks = model.sorted(model.mineOpen.filter { $0.plannedStartAt == nil && $0.dueAt == nil })
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("날짜 없는 할 일", count: tasks.count).padding(.horizontal, 12)
            if tasks.isEmpty {
                Text("모든 할 일에 날짜가 있습니다.").style(.small, Palette.fainter).padding(.horizontal, 12)
                Spacer()
            } else {
                Text("캘린더로 끌면 시간이 잡힙니다.").style(.small, Palette.fainter).padding(.horizontal, 12)
                ScrollView {
                    VStack(spacing: 0) { ForEach(tasks) { TaskRow(task: $0) } }.padding(.horizontal, 4)
                }
            }
        }
        .padding(.top, 6)
        .overlay(alignment: .leading) { Rectangle().fill(Palette.line).frame(width: 1) }
    }
}
