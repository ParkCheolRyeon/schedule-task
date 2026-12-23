import GadakCore
import SwiftUI

/// 하루 또는 일주일을 시간 눈금 위에 그린다.
/// 빈 곳을 끌면 일정이 생기고, 일정을 끌면 옮겨지고, 아래 끝을 끌면 길이가 바뀐다.
struct TimeGrid: View {
    @Environment(AppModel.self) private var model
    var days: [Date]
    var showsHeader = true
    var hourHeight = 50.0
    var openDay: ((Date) -> Void)?

    @State private var drag: Drag?
    @State private var draft: EventDraft?
    @State private var pendingMove: PendingMove?
    @State private var dropDay: Date?
    /// 팝오버를 닫으려고 누른 것이면 새 일정을 만들지 않는다.
    @State private var ignoresPress = false

    private let gutter = 50.0
    private static let step = 15

    private struct Drag: Equatable {
        enum Mode { case create, move, resize }
        var mode: Mode
        var entryID: String?
        var start: Date
        var end: Date
    }

    private struct PendingMove: Identifiable {
        var id = UUID()
        var entry: CalendarEntry
        var start: Date
        var end: Date
    }

    var body: some View {
        let range = DateInterval(start: days[0], end: model.dayRange(days[days.count - 1]).end)
        let entries = model.entries(in: range)
        VStack(spacing: 0) {
            if showsHeader { header }
            allDayRow(entries.filter(\.isAllDay))
            ScrollViewReader { scroller in
                ScrollView {
                    grid(entries.filter { !$0.isAllDay })
                        .frame(height: hourHeight * 24)
                        .padding(.vertical, 8)
                }
                .onAppear { scroller.scrollTo(firstVisibleHour, anchor: .top) }
            }
        }
        // 편집 창이 닫히면 끌어서 고른 자리 표시도 지운다. 남으면 새 일정 위를 덮어 누를 수 없다.
        .onChange(of: draft == nil) { if draft == nil { drag = nil } }
        .confirmationDialog("반복되는 일정입니다. 어디까지 옮길까요?", isPresented: Binding(get: { pendingMove != nil }, set: { if !$0 { pendingMove = nil } }), presenting: pendingMove) { move in
            Button("이 일정만") { model.move(move.entry, to: move.start, end: move.end, scope: .thisOne) }
            // 시스템 캘린더의 반복 일정은 끌어서 옮길 때 한 회차만 바꾼다.
            if case .event = move.entry.source { Button("모든 일정") { model.move(move.entry, to: move.start, end: move.end, scope: .all) } }
            Button("취소", role: .cancel) {}
        }
    }

    /// 업무 시작 한 시간 전부터 보인다. 지금이 그 화면에 안 들어오면 지금이 보이게 옮긴다.
    private var firstVisibleHour: Int {
        let usual = max(0, model.preferences.workdayStart - 1)
        guard days.contains(where: { model.calendar.isDate($0, inSameDayAs: model.now) }) else { return usual }
        let hour = model.calendar.component(.hour, from: model.now)
        if hour < usual { return max(0, hour - 1) }
        return hour > usual + 8 ? min(hour - 6, 14) : usual
    }

    // MARK: 머리글과 종일 줄

    private var header: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter, height: 1)
            ForEach(days, id: \.self) { day in
                let isToday = model.calendar.isDate(day, inSameDayAs: model.now)
                Button { openDay?(day) } label: {
                    HStack(spacing: 6) {
                        Text(model.clock.weekday(day)).style(.small, isToday ? Palette.signal : Palette.faint)
                        Text("\(model.calendar.component(.day, from: day))").style(.title, isToday ? Palette.onFill : Palette.ink).monospacedDigit()
                            .padding(.horizontal, isToday ? 7 : 0).frame(minHeight: 26)
                            .background(isToday ? Palette.signal : .clear, in: .capsule)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 8).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.clock.fullDay(day))
            }
        }
        .frame(height: 38)
    }

    private func allDayRow(_ entries: [CalendarEntry]) -> some View {
        let bars = CalendarLayout.bars(for: entries.map { DateInterval(start: $0.start, end: $0.end) }, days: days, calendar: model.calendar)
        let rows = (bars.map(\.row).max() ?? -1) + 1
        let visible = min(rows, 5)
        return HStack(alignment: .top, spacing: 0) {
            Text(rows > 0 ? "종일" : "").style(.tiny, Palette.fainter).frame(width: gutter - 8, alignment: .trailing).padding(.trailing, 8).padding(.top, 6)
            GeometryReader { proxy in
                let width = proxy.size.width / Double(days.count)
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        Color.clear.contentShape(.rect)
                            .background(dropDay == day ? Palette.selected : .clear)
                            .dropDestination(for: String.self) { items, _ in items.first.map { model.drop($0, on: day) } ?? false } isTargeted: { isOn in
                                if isOn { dropDay = day } else if dropDay == day { dropDay = nil }
                            }
                    }
                }
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        Color.clear.frame(height: max(1, Double(rows) * 22 + 4))
                        ForEach(bars, id: \.index) { bar in
                            EntryChip(entry: entries[bar.index], continuesBefore: bar.continuesBefore, continuesAfter: bar.continuesAfter)
                                .frame(width: max(0, width * Double(bar.lastDay - bar.firstDay + 1) - 6), height: 20)
                                .offset(x: width * Double(bar.firstDay) + 3, y: 3 + 22 * Double(bar.row))
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(rows > visible ? .automatic : .never)
            }
        }
        .frame(height: rows == 0 ? 10 : Double(visible) * 22 + 6)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    // MARK: 시간 눈금

    private func grid(_ entries: [CalendarEntry]) -> some View {
        GeometryReader { proxy in
            let width = max(1, (proxy.size.width - gutter) / Double(days.count))
            ZStack(alignment: .topLeading) {
                offHours(width: proxy.size.width)
                lines(width: proxy.size.width, column: width)
                // 스크롤 위치를 잡기 위한 눈금 이름표. 빈 곳을 끄는 동작을 가로막지 않는다.
                VStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { hour in
                        Text(hour == 0 ? "" : "\(hour):00").style(.tiny, Palette.fainter).monospacedDigit()
                            .frame(width: gutter - 8, height: hourHeight, alignment: .topTrailing).offset(y: -6).id(hour)
                    }
                }
                .allowsHitTesting(false)
                Color.clear.contentShape(.rect).padding(.leading, gutter)
                    .gesture(creation(column: width))
                ForEach(days.indices, id: \.self) { index in column(index, entries: entries, width: width) }
                if let drag, drag.mode == .create { selection(drag, column: width) }
                nowLine(column: width)
            }
            .coordinateSpace(.named("grid"))
            // 이미 일정이 있는 자리에도 놓을 수 있게 눈금 전체가 받는다.
            .dropDestination(for: String.self) { items, location in
                guard let item = items.first else { return false }
                return plan(item, at: date(x: location.x - gutter, y: location.y, column: width))
            }
        }
    }

    private func offHours(width: Double) -> some View {
        let start = Double(model.preferences.workdayStart) * hourHeight
        let end = Double(model.preferences.workdayEnd) * hourHeight
        return ZStack(alignment: .topLeading) {
            Palette.sunken.opacity(0.45).frame(width: max(0, width - gutter), height: max(0, start)).offset(x: gutter)
            Palette.sunken.opacity(0.45).frame(width: max(0, width - gutter), height: max(0, hourHeight * 24 - end)).offset(x: gutter, y: end)
        }
        .allowsHitTesting(false)
    }

    private func lines(width: Double, column: Double) -> some View {
        Canvas { context, size in
            for hour in 0...24 {
                let y = Double(hour) * hourHeight
                context.fill(Path(CGRect(x: gutter, y: y, width: max(0, size.width - gutter), height: 1)), with: .color(Palette.line))
            }
            for index in days.indices.dropFirst() {
                context.fill(Path(CGRect(x: gutter + column * Double(index), y: 0, width: 1, height: size.height)), with: .color(Palette.line))
            }
        }
        .allowsHitTesting(false)
    }

    private func column(_ index: Int, entries: [CalendarEntry], width: Double) -> some View {
        let day = model.dayRange(days[index])
        // 끌고 있는 일정은 새 위치 기준으로 다시 배치한다.
        let shown = entries.map { entry -> CalendarEntry in
            guard let drag, drag.entryID == entry.id else { return entry }
            var moved = entry
            moved.start = drag.start
            moved.end = drag.end
            return moved
        }.filter { $0.start < day.end && ($0.end > day.start || $0.start >= day.start) }
        let clipped = shown.map { DateInterval(start: max($0.start, day.start), end: max(max($0.start, day.start), min($0.end, day.end))) }
        let minimum = 22.0
        let slots = CalendarLayout.slots(for: clipped, minimumLength: minimum / hourHeight * 3600)
        return ForEach(shown.indices, id: \.self) { position in
            let entry = shown[position]
            let slot = slots[position]
            let top = clipped[position].start.timeIntervalSince(day.start) / 3600 * hourHeight
            let height = max(minimum, clipped[position].duration / 3600 * hourHeight)
            let unit = (width - 8) / Double(slot.columns)
            // 끄는 동안 entry는 새 위치를 가리키므로, 이동량은 늘 원래 일정에서 센다.
            let origin = entries.first { $0.id == entry.id } ?? entry
            EntryBlock(entry: entry, height: height - 2, isDragging: drag?.entryID == entry.id)
                .frame(width: max(0, unit * Double(slot.span) - 2), height: height - 2)
                .overlay(alignment: .bottom) {
                    if entry.isResizable {
                        Color.clear.frame(height: 7).contentShape(.rect).pointerStyle(.frameResize(position: .bottom))
                            .highPriorityGesture(resizing(origin))
                    }
                }
                .gesture(moving(origin, column: width), isEnabled: entry.isMovable)
                .offset(x: gutter + width * Double(index) + 3 + unit * Double(slot.column), y: top + 1)
                .zIndex(drag?.entryID == entry.id ? 10 : 1)
        }
    }

    @ViewBuilder private func nowLine(column: Double) -> some View {
        if let index = days.firstIndex(where: { model.calendar.isDate($0, inSameDayAs: model.now) }) {
            let y = model.now.timeIntervalSince(model.calendar.startOfDay(for: model.now)) / 3600 * hourHeight
            ZStack(alignment: .leading) {
                Rectangle().fill(Palette.signal).frame(width: max(0, column - 4), height: 1.5).offset(x: gutter + column * Double(index))
                Circle().fill(Palette.signal).frame(width: 7, height: 7).offset(x: gutter + column * Double(index) - 3.5)
            }
            .frame(height: 8)
            .offset(y: y - 4)
            .zIndex(20)
            .allowsHitTesting(false)
            .accessibilityLabel("지금 \(model.clock.time(model.now))")
        }
    }

    private func selection(_ drag: Drag, column: Double) -> some View {
        let index = days.lastIndex { $0 <= drag.start } ?? 0
        let top = drag.start.timeIntervalSince(days[index]) / 3600 * hourHeight
        let height = max(12, drag.end.timeIntervalSince(drag.start) / 3600 * hourHeight)
        return RoundedRectangle(cornerRadius: Radius.block).fill(Palette.accent.opacity(0.22)).strokeBorder(Palette.accent, lineWidth: 1.2)
            .overlay(alignment: .topLeading) { Text("\(model.clock.time(drag.start)) ~ \(model.clock.time(drag.end))").style(.smallStrong, Palette.accent).monospacedDigit().padding(6) }
            .frame(width: max(0, column - 8), height: height)
            .popover(item: model.closing($draft), arrowEdge: .trailing) { value in
                EventEditor(draft: value) { draft = nil }
            }
            .offset(x: gutter + column * Double(index) + 3, y: top)
            .zIndex(15)
    }

    // MARK: 끌기

    private func date(x: Double, y: Double, column: Double) -> Date {
        let index = min(max(Int(x / column), 0), days.count - 1)
        let minutes = min(max(CalendarLayout.snap(minutes: y / hourHeight * 60, to: Self.step), 0), 24 * 60 - Self.step)
        return model.calendar.date(byAdding: .minute, value: minutes, to: days[index]) ?? days[index]
    }

    /// 끌면 그만큼, 그냥 누르면 기본 길이만큼 새 일정을 만든다.
    private func creation(column: Double) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("grid"))
            .onChanged { value in
                if draft != nil || model.isClosingPopover, value.translation == .zero { ignoresPress = true }
                guard !ignoresPress, draft == nil, abs(value.translation.height) > 4 else { return }
                let first = date(x: value.startLocation.x - gutter, y: value.startLocation.y, column: column)
                let last = date(x: value.startLocation.x - gutter, y: value.location.y, column: column)
                drag = Drag(mode: .create, start: min(first, last), end: max(max(first, last), min(first, last).addingTimeInterval(Double(Self.step) * 60)))
            }
            .onEnded { value in
                guard !ignoresPress else {
                    ignoresPress = false
                    return
                }
                if drag?.mode != .create {
                    let start = date(x: value.startLocation.x - gutter, y: value.startLocation.y - hourHeight / 4, column: column)
                    drag = Drag(mode: .create, start: start, end: start.addingTimeInterval(Double(model.preferences.eventMinutes) * 60))
                }
                if let drag { draft = model.newDraft(start: drag.start, end: drag.end) }
            }
    }

    private func moving(_ entry: CalendarEntry, column: Double) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("grid"))
            .onChanged { value in
                let minutes = CalendarLayout.snap(minutes: value.translation.height / hourHeight * 60, to: Self.step)
                let dayShift = Int((value.translation.width / column).rounded())
                guard let shifted = model.calendar.date(byAdding: .day, value: dayShift, to: entry.start) else { return }
                let start = shifted.addingTimeInterval(Double(minutes) * 60)
                guard start >= days[0], start < model.dayRange(days[days.count - 1]).end else { return }
                drag = Drag(mode: .move, entryID: entry.id, start: start, end: start.addingTimeInterval(entry.end.timeIntervalSince(entry.start)))
            }
            .onEnded { _ in finish(entry) }
    }

    private func resizing(_ entry: CalendarEntry) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("grid"))
            .onChanged { value in
                let minutes = CalendarLayout.snap(minutes: value.translation.height / hourHeight * 60, to: Self.step)
                let end = max(entry.start.addingTimeInterval(Double(Self.step) * 60), entry.end.addingTimeInterval(Double(minutes) * 60))
                drag = Drag(mode: .resize, entryID: entry.id, start: entry.start, end: end)
            }
            .onEnded { _ in finish(entry) }
    }

    private func finish(_ entry: CalendarEntry) {
        guard let result = drag, result.entryID == entry.id else { return }
        drag = nil
        guard result.start != entry.start || result.end != entry.end else { return }
        if entry.isRecurring {
            pendingMove = PendingMove(entry: entry, start: result.start, end: result.end)
        } else {
            model.move(entry, to: result.start, end: result.end)
        }
    }

    /// 할 일을 시간 위에 놓으면 작업 시간을 잡는다.
    private func plan(_ payload: String, at date: Date) -> Bool {
        guard payload.hasPrefix("task:") else { return model.drop(payload, on: model.calendar.startOfDay(for: date)) }
        let id = String(payload.dropFirst(5))
        guard model.index.tasks[id] != nil else { return false }
        model.change("작업 시간 잡기") { $0.updateTask(id) { $0.plannedStartAt = date } }
        return true
    }
}

/// 시간 눈금 위의 일정 한 칸.
struct EntryBlock: View {
    @Environment(AppModel.self) private var model
    var entry: CalendarEntry
    var height: Double
    var isDragging = false
    @State private var draft: EventDraft?
    @State private var isHovering = false

    var body: some View {
        let isShort = height < 36
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: isShort ? .center : .top, spacing: 5) {
                if isShort || !isPlain { EntryMark(entry: entry).padding(.top, isShort ? 0 : 2) }
                if isShort {
                    // 시각은 제목이 다 들어가고도 자리가 남을 때만 붙인다.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            title.fixedSize()
                            Text(model.clock.time(entry.start)).font(TextStyle.tiny.font).monospacedDigit().opacity(0.7).fixedSize()
                        }
                        title.lineLimit(1)
                    }
                } else {
                    title.lineLimit(2)
                }
            }
            if !isShort {
                ViewThatFits(in: .horizontal) {
                    Text(caption).fixedSize()
                    Text(model.clock.time(entry.start)).lineLimit(1)
                }
                .font(TextStyle.small.font).monospacedDigit().opacity(0.75)
                if height > 62, !entry.location.isEmpty { Text(entry.location).font(TextStyle.small.font).opacity(0.75).lineLimit(1) }
            }
        }
        .foregroundStyle(entry.isDone ? Palette.fainter : Palette.ink)
        .padding(.horizontal, 7)
        .padding(.vertical, isShort ? 0 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isShort ? .leading : .topLeading)
        .background {
            // 반투명 색 아래로 눈금이 비치지 않게 바탕을 먼저 깐다.
            RoundedRectangle(cornerRadius: Radius.block).fill(Palette.canvas)
            RoundedRectangle(cornerRadius: Radius.block).fill(entry.tint.opacity(isHovering || isDragging ? 0.30 : isDue ? 0.08 : 0.20))
            if isPlanned { RoundedRectangle(cornerRadius: Radius.block).strokeBorder(entry.tint.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
        }
        .shadow(color: .black.opacity(isDragging ? 0.22 : 0), radius: 8, y: 3)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .onTapGesture { tap() }
        .popover(item: model.closing($draft), arrowEdge: .trailing) { value in EventEditor(draft: value) { draft = nil } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { tap() }
    }

    private var title: Text { Text(entry.title).font(TextStyle.smallStrong.font).strikethrough(entry.isDone) }

    private var isPlain: Bool {
        switch entry.source {
        case .event, .system: true
        default: false
        }
    }

    private var isDue: Bool { if case .due = entry.source { true } else { false } }
    private var isPlanned: Bool { if case .plan = entry.source { true } else { false } }
    private var caption: String { "\(model.clock.time(entry.start)) ~ \(model.clock.time(entry.end))" }

    private func tap() {
        switch entry.source {
        case .due(let task), .plan(let task): model.select(.task(task.id))
        case .followUp(let thread): model.select(.thread(thread.id))
        case .event, .system: draft = model.draft(for: entry)
        }
    }
}
