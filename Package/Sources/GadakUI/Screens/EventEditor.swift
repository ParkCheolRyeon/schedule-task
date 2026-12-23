import GadakCore
import SwiftUI

/// 일정 하나를 만들거나 고치는 동안의 값.
struct EventDraft: Identifiable, Equatable {
    enum Target: Equatable {
        case new
        case event(EventItem, occurrence: Date)
        case system(SystemEvent)
    }

    var id = UUID()
    var target: Target
    var title = ""
    var start: Date
    /// 화면에서는 종일 일정의 마지막 날을 그대로 보여 준다.
    var end: Date
    var isAllDay = false
    var location = ""
    var notes = ""
    var projectID: RecordID?
    var calendarID = ""
    var repeats: Recurrence.Frequency?
    var repeatsUntil: Date?
    var remindBefore: [Int] = []

    var isNew: Bool { target == .new }

    var isRecurring: Bool {
        switch target {
        case .new: false
        case .event(let event, _): event.recurrence != nil
        case .system(let event): event.isRecurring
        }
    }

    var recurrence: Recurrence? { repeats.map { Recurrence(frequency: $0, until: repeatsUntil) } }
}

extension AppModel {
    /// 팝오버 바깥을 눌러 막 닫히는 중인지. 그 누르기가 새 일정까지 만들지 않게 한다.
    var isClosingPopover: Bool { Date.now.timeIntervalSince(popoverClosedAt) < 0.4 }

    func closing(_ draft: Binding<EventDraft?>) -> Binding<EventDraft?> {
        Binding(
            get: { draft.wrappedValue },
            set: { value in
                if value == nil { self.popoverClosedAt = .now }
                draft.wrappedValue = value
            })
    }

    func newDraft(start: Date, end: Date, isAllDay: Bool = false) -> EventDraft {
        let isUsable = calendars.access == .granted && calendars.calendars.contains { $0.id == preferences.defaultCalendarID && $0.isWritable }
        return EventDraft(target: .new, start: start, end: end, isAllDay: isAllDay, calendarID: isUsable ? preferences.defaultCalendarID : "")
    }

    func draft(for entry: CalendarEntry) -> EventDraft? {
        func lastDay(_ end: Date) -> Date { entry.isAllDay ? calendar.date(byAdding: .day, value: -1, to: end) ?? end : end }
        switch entry.source {
        case .event(let event):
            return EventDraft(
                target: .event(event, occurrence: entry.start), title: event.title, start: entry.start, end: lastDay(entry.end), isAllDay: event.isAllDay,
                location: event.location, notes: event.notes, projectID: event.projectID, repeats: event.recurrence?.frequency,
                repeatsUntil: event.recurrence?.until, remindBefore: event.remindBefore)
        case .system(let event):
            return EventDraft(
                target: .system(event), title: event.title, start: event.start, end: lastDay(event.end), isAllDay: event.isAllDay, location: event.location,
                notes: event.notes, calendarID: event.calendarID, remindBefore: calendars.reminders(of: event))
        default: return nil
        }
    }

    func save(_ draft: EventDraft, scope: Dataset.EventScope) {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = draft.isAllDay ? calendar.startOfDay(for: draft.start) : draft.start
        // 종일 일정은 마지막 날의 다음 날 0시까지로 저장한다.
        let end = draft.isAllDay ? calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(draft.start, draft.end))) ?? start : max(draft.start, draft.end)
        let name = title.isEmpty ? "새 일정" : title
        switch draft.target {
        case .new:
            saveNewEvent(
                EventItem(
                    projectID: draft.projectID, title: name, startAt: start, endAt: end, isAllDay: draft.isAllDay, location: draft.location, notes: draft.notes,
                    recurrence: draft.recurrence, remindBefore: draft.remindBefore), in: draft.calendarID)
        case .event(let event, let occurrence):
            change("일정 고치기") { data in
                guard let id = data.moveEvent(event.id, occurrence: occurrence, to: start, end: end, scope: scope) else { return }
                data.updateEvent(id) {
                    $0.title = name
                    $0.isAllDay = draft.isAllDay
                    $0.location = draft.location
                    $0.notes = draft.notes
                    $0.projectID = draft.projectID
                    $0.remindBefore = draft.remindBefore
                    if scope == .all || event.recurrence == nil { $0.recurrence = draft.recurrence }
                }
            }
        case .system(let event):
            attempt {
                try calendars.update(
                    event,
                    with: .init(title: name, start: start, end: end, isAllDay: draft.isAllDay, location: draft.location, notes: draft.notes, remindBefore: draft.remindBefore),
                    allFuture: scope == .all)
            }
            reschedule()
        }
    }

    func delete(_ draft: EventDraft, scope: Dataset.EventScope) {
        switch draft.target {
        case .new: break
        case .event(let event, let occurrence): change("일정 삭제") { $0.deleteEvent(event.id, occurrence: occurrence, scope: scope) }
        case .system(let event):
            attempt { try calendars.delete(event, allFuture: scope == .all) }
            reschedule()
        }
    }
}

struct EventEditor: View {
    @Environment(AppModel.self) private var model
    @State var draft: EventDraft
    var close: () -> Void
    @State private var question: Question?
    @FocusState private var isTitleFocused: Bool

    private enum Question: Identifiable {
        case save, delete
        var id: Self { self }
    }

    private var isReadOnly: Bool {
        if case .system(let event) = draft.target { return !event.isWritable }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("일정 이름", text: $draft.title, prompt: .hint("일정 이름"), axis: .vertical).accessibilityLabel("일정 이름").textFieldStyle(.plain).font(TextStyle.title.font).focused($isTitleFocused)
            VStack(alignment: .leading, spacing: 8) {
                line("종일") { Toggle("종일", isOn: $draft.isAllDay).toggleStyle(.switch).controlSize(.mini).labelsHidden() }
                line("시작") { DatePicker("시작", selection: startBinding, displayedComponents: parts).labelsHidden() }
                line("끝") { DatePicker("끝", selection: $draft.end, in: draft.start..., displayedComponents: parts).labelsHidden() }
                if canRepeat {
                    line("반복") {
                        Picker("반복", selection: $draft.repeats) {
                            Text("안 함").tag(Recurrence.Frequency?.none)
                            ForEach(Recurrence.Frequency.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    if draft.repeats != nil { line("반복 끝") { DayPicker(date: draft.repeatsUntil) { draft.repeatsUntil = $0 } } }
                }
                line("알림") { ReminderPicker(leads: draft.remindBefore, fallback: model.preferences.eventLead) { draft.remindBefore = $0 } }
                if draft.isNew { line("저장할 곳") { calendarMenu } } else if case .system(let event) = draft.target { line("캘린더") { Text(calendarName(event)).style(.body) } }
                if draft.calendarID.isEmpty { line("프로젝트") { ProjectMenu(selection: draft.projectID) { draft.projectID = $0 } } }
                line("장소") { TextField("장소나 회의 링크", text: $draft.location, prompt: .hint("장소나 회의 링크")).accessibilityLabel("장소나 회의 링크").fieldBox() }
                line("메모") { TextField("메모", text: $draft.notes, prompt: .hint("메모"), axis: .vertical).accessibilityLabel("메모").lineLimit(1...6).fieldBox() }
            }
            .disabled(isReadOnly)
            HStack {
                if !draft.isNew, !isReadOnly { Button("삭제") { draft.isRecurring ? question = .delete : finish(.delete, .all) }.buttonStyle(SolidButtonStyle(kind: .danger)) }
                if let url = meetingURL { Link("회의 열기", destination: url).style(.strong, Palette.accent) }
                Spacer()
                Button(isReadOnly ? "닫기" : "취소", action: close).buttonStyle(SolidButtonStyle()).keyboardShortcut(.cancelAction)
                if !isReadOnly {
                    Button(draft.isNew ? "추가" : "저장") { draft.isRecurring ? question = .save : finish(.save, .all) }
                        .buttonStyle(SolidButtonStyle(kind: .primary)).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(16)
        .frame(width: 340)
        .task { if draft.isNew { isTitleFocused = true } }
        .confirmationDialog(
            question == .delete ? "반복되는 일정입니다. 무엇을 삭제할까요?" : "반복되는 일정입니다. 어디까지 바꿀까요?",
            isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }), presenting: question
        ) { question in
            Button("이 일정만") { finish(question, .thisOne) }
            Button(allTitle, role: question == .delete ? .destructive : nil) { finish(question, .all) }
            Button("취소", role: .cancel) {}
        }
    }

    /// 시스템 캘린더는 "이 일정과 이후"만 지원하고, 가닥 일정은 전체를 바꾼다.
    private var allTitle: String { if case .system = draft.target { "이 일정과 이후 모두" } else { "모든 일정" } }

    private var canRepeat: Bool { if case .system = draft.target { false } else { true } }

    private var parts: DatePickerComponents { draft.isAllDay ? .date : [.date, .hourAndMinute] }

    /// 시작을 옮기면 길이를 유지한 채 끝도 따라간다.
    private var startBinding: Binding<Date> {
        Binding(
            get: { draft.start },
            set: { start in
                let length = max(0, draft.end.timeIntervalSince(draft.start))
                draft.start = start
                draft.end = start.addingTimeInterval(length)
            })
    }

    private var meetingURL: URL? {
        let text = draft.location + " " + draft.notes
        return text.firstMatch(of: /https?:\/\/[^\s<>"]+/).flatMap { URL(string: String($0.0)) }
    }

    private func calendarName(_ event: SystemEvent) -> String { model.calendars.calendars.first { $0.id == event.calendarID }?.title ?? "시스템 캘린더" }

    private var calendarMenu: some View {
        let options = model.calendars.access == .granted ? model.calendars.calendars.filter(\.isWritable) : []
        return Picker("저장할 곳", selection: $draft.calendarID) {
            Text("가닥 안에만").tag("")
            ForEach(options) { Text("\($0.title) (\($0.account))").tag($0.id) }
        }
        .labelsHidden().fixedSize()
    }

    private func line<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).style(.small, Palette.faint).frame(width: 52, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }

    private func finish(_ question: Question, _ scope: Dataset.EventScope) {
        close()
        switch question {
        case .save: model.save(draft, scope: scope)
        case .delete: model.delete(draft, scope: scope)
        }
    }
}
