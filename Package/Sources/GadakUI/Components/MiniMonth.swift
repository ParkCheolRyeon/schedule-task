import GadakCore
import SwiftUI

/// 사이드바와 날짜 고르기에 쓰는 작은 달력.
struct MiniMonth: View {
    @Environment(AppModel.self) private var model
    var selected: Date?
    /// 이 날짜들 아래에 점을 찍는다.
    var marked: Set<Date> = []
    var choose: (Date) -> Void
    @State private var month: Date?

    var body: some View {
        let calendar = model.calendar
        let shown = month ?? selected ?? model.now
        let weeks = CalendarLayout.monthGrid(containing: shown, calendar: calendar)
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                Text(model.clock.month(shown)).style(.smallStrong)
                Spacer()
                IconButton(name: "이전 달", symbol: "chevron.left") { month = calendar.date(byAdding: .month, value: -1, to: shown) }
                IconButton(name: "다음 달", symbol: "chevron.right") { month = calendar.date(byAdding: .month, value: 1, to: shown) }
            }
            .padding(.leading, 7)
            Grid(horizontalSpacing: 0, verticalSpacing: 1) {
                if let week = weeks.first {
                    GridRow { ForEach(week, id: \.self) { day in Text(model.clock.weekday(day)).style(.tiny, Palette.fainter).frame(maxWidth: .infinity).frame(height: 18) } }
                }
                ForEach(weeks, id: \.first) { week in
                    GridRow { ForEach(week, id: \.self) { day in cell(day, isInMonth: calendar.isDate(day, equalTo: shown, toGranularity: .month)) } }
                }
            }
        }
        .onChange(of: selected) { month = nil }
    }

    private func cell(_ day: Date, isInMonth: Bool) -> some View {
        let isToday = model.calendar.isDate(day, inSameDayAs: model.now)
        let isSelected = selected.map { model.calendar.isDate($0, inSameDayAs: day) } ?? false
        return Button {
            choose(day)
        } label: {
            Text("\(model.calendar.component(.day, from: day))")
                .style(isToday || isSelected ? .smallStrong : .small, isToday ? Palette.signal : isInMonth ? Palette.ink : Palette.fainter.opacity(0.6))
                .monospacedDigit()
                .frame(width: 24, height: 24)
                .background(isSelected ? Palette.selected : .clear, in: .circle)
                .overlay(alignment: .bottom) { if marked.contains(day) { Circle().fill(Palette.fainter).frame(width: 3, height: 3) } }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.clock.fullDay(day))
    }
}
