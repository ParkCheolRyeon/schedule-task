import GadakCore
import SwiftUI

struct MonthView: View {
    @Environment(AppModel.self) private var model
    var date: Date
    var openDay: (Date) -> Void

    var body: some View {
        let weeks = CalendarLayout.monthGrid(containing: date, calendar: model.calendar)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(weeks.first ?? [], id: \.self) { day in
                    Text(model.clock.weekday(day)).style(.small, Palette.faint).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 9)
                }
            }
            .frame(height: 24)
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    ForEach(weeks, id: \.first) { week in
                        WeekRow(days: week, month: date, height: proxy.size.height / Double(max(1, weeks.count)), openDay: openDay)
                    }
                }
            }
        }
    }
}

private struct WeekRow: View {
    @Environment(AppModel.self) private var model
    var days: [Date]
    var month: Date
    var height: Double
    var openDay: (Date) -> Void
    @State private var target: Date?
    @State private var draft: EventDraft?

    private let headerHeight = 30.0
    private let rowHeight = 21.0

    var body: some View {
        let range = DateInterval(start: days[0], end: model.calendar.date(byAdding: .day, value: 1, to: days[6]) ?? days[6])
        let entries = model.entries(in: range)
        let bars = CalendarLayout.bars(for: entries.map { DateInterval(start: $0.start, end: $0.end) }, days: days, calendar: model.calendar)
        let capacity = max(1, Int((height - headerHeight - 4) / rowHeight))
        // 넘치는 날은 마지막 줄을 "더 보기"에 내준다.
        let counts = days.indices.map { day in bars.filter { $0.firstDay <= day && day <= $0.lastDay }.map(\.row).max().map { $0 + 1 } ?? 0 }
        GeometryReader { proxy in
            let width = proxy.size.width / 7
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) { ForEach(days, id: \.self) { day in cell(day) } }
                ForEach(bars, id: \.index) { bar in
                    let isCrowded = (bar.firstDay...bar.lastDay).contains { counts[$0] > capacity }
                    if bar.row < (isCrowded ? capacity - 1 : capacity) {
                        EntryChip(entry: entries[bar.index], continuesBefore: bar.continuesBefore, continuesAfter: bar.continuesAfter)
                            .frame(width: max(0, width * Double(bar.lastDay - bar.firstDay + 1) - 6), height: rowHeight - 2)
                            .offset(x: width * Double(bar.firstDay) + 3, y: headerHeight + rowHeight * Double(bar.row))
                    }
                }
                ForEach(days.indices, id: \.self) { index in
                    if counts[index] > capacity {
                        let hidden = bars.count { bar in
                            guard bar.firstDay <= index, index <= bar.lastDay else { return false }
                            let isCrowded = (bar.firstDay...bar.lastDay).contains { counts[$0] > capacity }
                            return bar.row >= (isCrowded ? capacity - 1 : capacity)
                        }
                        Button { openDay(days[index]) } label: {
                            Text("\(hidden)개 더").style(.small, Palette.faint).padding(.horizontal, 6).frame(height: rowHeight - 2).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .offset(x: width * Double(index) + 3, y: headerHeight + rowHeight * Double(capacity - 1))
                    }
                }
            }
        }
        .frame(height: height)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private func cell(_ day: Date) -> some View {
        let isToday = model.calendar.isDate(day, inSameDayAs: model.now)
        let isInMonth = model.calendar.isDate(day, equalTo: month, toGranularity: .month)
        let number = model.calendar.component(.day, from: day)
        return VStack {
            HStack {
                Button { openDay(day) } label: {
                    Text(number == 1 ? "\(model.calendar.component(.month, from: day))월 1일" : "\(number)")
                        .style(isToday ? .strong : .body, isToday ? Palette.onFill : isInMonth ? Palette.ink : Palette.fainter)
                        .monospacedDigit()
                        .padding(.horizontal, isToday ? 6 : 4).frame(minWidth: 22, minHeight: 22)
                        .background(isToday ? Palette.signal : .clear, in: .capsule)
                }
                .buttonStyle(.plain)
                .help("\(model.clock.fullDay(day)) 보기")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5).padding(.top, 5)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(target == day ? Palette.selected : model.calendar.isDateInWeekend(day) ? Palette.sunken.opacity(0.35) : .clear)
        .overlay(alignment: .leading) { if day != days[0] { Rectangle().fill(Palette.line).frame(width: 1) } }
        .contentShape(.rect)
        .onTapGesture { create(on: day) }
        .dropDestination(for: String.self) { items, _ in items.first.map { model.drop($0, on: day) } ?? false } isTargeted: { isOn in
            if isOn { target = day } else if target == day { target = nil }
        }
        .popover(item: Binding(get: { draft.flatMap { model.calendar.isDate($0.start, inSameDayAs: day) ? $0 : nil } }, set: { if $0 == nil { model.popoverClosedAt = .now }; draft = $0 }), arrowEdge: .trailing) { value in
            EventEditor(draft: value) { draft = nil }
        }
    }

    private func create(on day: Date) {
        guard draft == nil, !model.isClosingPopover else { return }
        let start = model.calendar.date(bySettingHour: model.preferences.workdayStart, minute: 0, second: 0, of: day) ?? day
        draft = model.newDraft(start: start, end: start.addingTimeInterval(Double(model.preferences.eventMinutes) * 60))
    }
}

/// 월 화면과 종일 줄에 쓰는 한 줄짜리 일정.
struct EntryChip: View {
    @Environment(AppModel.self) private var model
    var entry: CalendarEntry
    var continuesBefore = false
    var continuesAfter = false
    @State private var draft: EventDraft?
    @State private var isHovering = false

    var body: some View {
        // 버튼으로 만들면 끌어 옮기기가 막히므로 누르기와 끌기를 따로 단다.
        Group {
            HStack(spacing: 4) {
                EntryMark(entry: entry)
                if entry.isAllDay {
                    title.lineLimit(1)
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) {
                            title.fixedSize()
                            Spacer(minLength: 2)
                            Text(model.clock.time(entry.start)).font(TextStyle.tiny.font).monospacedDigit().opacity(0.75).fixedSize()
                        }
                        title.lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(entry.isDone ? Palette.fainter : Palette.ink)
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(fill, in: .rect(topLeadingRadius: continuesBefore ? 0 : 5, bottomLeadingRadius: continuesBefore ? 0 : 5, bottomTrailingRadius: continuesAfter ? 0 : 5, topTrailingRadius: continuesAfter ? 0 : 5))
            .contentShape(.rect)
        }
        .onHover { isHovering = $0 }
        .onTapGesture { tap() }
        .draggable("entry:\(entry.id)")
        .help(entry.title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { tap() }
        .popover(item: model.closing($draft), arrowEdge: .trailing) { value in EventEditor(draft: value) { draft = nil } }
    }

    private var title: Text { Text(entry.title).font(TextStyle.small.font).strikethrough(entry.isDone) }

    private var fill: Color {
        switch entry.source {
        case .due, .followUp: isHovering ? Palette.hover : .clear
        default: entry.tint.opacity(isHovering ? 0.28 : entry.isAllDay ? 0.20 : 0.12)
        }
    }

    private func tap() {
        switch entry.source {
        case .due(let task), .plan(let task): model.select(.task(task.id))
        case .followUp(let thread): model.select(.thread(thread.id))
        case .event, .system: draft = model.draft(for: entry)
        }
    }
}

/// 일정은 점, 마감은 체크 칸, 스레드 확인은 깃발.
struct EntryMark: View {
    @Environment(AppModel.self) private var model
    var entry: CalendarEntry

    var body: some View {
        switch entry.source {
        case .due(let task), .plan(let task):
            CheckBox(isOn: task.isDone, tint: model.isLate(task) ? Palette.signal : entry.tint, size: 11) {
                model.change("할 일 완료") { $0.updateTask(task.id) { $0.status = $0.isDone ? .todo : .done } }
            }
        case .followUp: Image(systemName: "flag.fill").font(.system(size: 8)).foregroundStyle(entry.tint)
        case .event, .system: Circle().fill(entry.tint).frame(width: 6, height: 6)
        }
    }
}
