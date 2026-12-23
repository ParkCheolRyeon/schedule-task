import GadakCore
import SwiftUI

/// 캘린더에 그리는 한 칸. 앱 일정, 시스템 캘린더, 마감, 작업 시간, 스레드 확인일을 한 모양으로 다룬다.
struct CalendarEntry: Identifiable, Equatable {
    enum Source: Equatable {
        case event(EventItem)
        case system(SystemEvent)
        case due(TaskItem)
        case plan(TaskItem)
        case followUp(ThreadItem)
    }

    var id: String
    var source: Source
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var tint: Color
    var isDone = false

    var isMovable: Bool {
        if case .system(let event) = source { return event.isWritable }
        return true
    }

    /// 길이를 조절할 수 있는지. 마감은 한 시점이라 길이가 없다.
    var isResizable: Bool {
        switch source {
        case .event, .plan: true
        case .system(let event): event.isWritable
        case .due, .followUp: false
        }
    }

    var isRecurring: Bool {
        switch source {
        case .event(let event): event.recurrence != nil
        case .system(let event): event.isRecurring
        default: false
        }
    }

    var location: String {
        switch source {
        case .event(let event): event.location
        case .system(let event): event.location
        default: ""
        }
    }
}

extension AppModel {
    func visibleSystemEvents(in range: DateInterval) -> [SystemEvent] {
        calendars.events(in: range).filter { !preferences.hiddenCalendarIDs.contains($0.calendarID) }
    }

    /// 구간에 보일 모든 것. 종일이 먼저, 그다음 시작 순서.
    func entries(in range: DateInterval) -> [CalendarEntry] {
        var result: [CalendarEntry] = []
        for event in data.events {
            for occurrence in event.occurrences(in: range, calendar: calendar) {
                result.append(
                    CalendarEntry(
                        id: "event-\(event.id)-\(occurrence.start.timeIntervalSince1970)", source: .event(event), title: event.title, start: occurrence.start,
                        end: occurrence.end, isAllDay: event.isAllDay, tint: project(event.projectID).tint))
            }
        }
        for event in visibleSystemEvents(in: range) {
            result.append(
                CalendarEntry(
                    id: "system-\(event.id)", source: .system(event), title: event.title, start: event.start, end: event.end, isAllDay: event.isAllDay,
                    tint: Color(nsColor: event.color)))
        }
        if preferences.showsTasksInCalendar {
            // 다른 사람 할 일은 내가 기다리는 것만 보여 준다.
            for task in data.tasks {
                let tint = project(task.projectID).tint
                if let due = task.dueAt, range.start <= due, due < range.end, task.isMine || task.status == .waiting {
                    result.append(
                        CalendarEntry(
                            id: "due-\(task.id)", source: .due(task), title: task.title, start: due, end: due, isAllDay: !task.dueHasTime, tint: tint, isDone: task.isDone))
                }
                if let start = task.plannedStartAt {
                    let end = start.addingTimeInterval(Double(task.plannedMinutes) * 60)
                    if start < range.end, end > range.start {
                        result.append(
                            CalendarEntry(id: "plan-\(task.id)", source: .plan(task), title: task.title, start: start, end: end, isAllDay: false, tint: tint, isDone: task.isDone))
                    }
                }
            }
            for thread in data.threads where thread.state != .done {
                guard let day = thread.followUpOn, range.start <= day, day < range.end else { continue }
                result.append(
                    CalendarEntry(
                        id: "follow-\(thread.id)", source: .followUp(thread), title: thread.title, start: day, end: day, isAllDay: true, tint: project(thread.projectID).tint))
            }
        }
        return result.sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.title, $0.id) < ($1.isAllDay ? 0 : 1, $1.start, $1.title, $1.id) }
    }

    func dayRange(_ date: Date) -> DateInterval {
        let start = calendar.startOfDay(for: date)
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400))
    }

    /// 끌어서 옮기거나 길이를 바꾼 결과를 저장한다.
    func move(_ entry: CalendarEntry, to start: Date, end: Date, scope: Dataset.EventScope = .thisOne) {
        guard start != entry.start || end != entry.end else { return }
        switch entry.source {
        case .event(let event):
            change("일정 옮기기") { $0.moveEvent(event.id, occurrence: entry.start, to: start, end: end, scope: scope) }
        case .system(let event):
            attempt { try calendars.move(event, to: start, end: end) }
            reschedule()
        case .due(let task):
            change("마감 옮기기") { $0.updateTask(task.id) { $0.dueAt = start } }
        case .plan(let task):
            change("작업 시간 옮기기") {
                $0.updateTask(task.id) {
                    $0.plannedStartAt = start
                    $0.plannedMinutes = max(15, Int(end.timeIntervalSince(start) / 60))
                }
            }
        case .followUp(let thread):
            change("확인할 날 옮기기") { $0.updateThread(thread.id) { $0.followUpOn = calendar.startOfDay(for: start) } }
        }
    }

    /// 다른 날로 끌어 놓기. 시각은 그대로 둔다.
    func move(_ entry: CalendarEntry, toDay day: Date) {
        let shift = calendar.dateComponents([.day], from: calendar.startOfDay(for: entry.start), to: calendar.startOfDay(for: day)).day ?? 0
        guard shift != 0, let start = calendar.date(byAdding: .day, value: shift, to: entry.start), let end = calendar.date(byAdding: .day, value: shift, to: entry.end)
        else { return }
        move(entry, to: start, end: end)
    }

    /// 캘린더 끌어 놓기에 쓰는 식별자에서 원래 항목을 찾는다.
    func drop(_ payload: String, on day: Date) -> Bool {
        if payload.hasPrefix("task:") {
            let id = String(payload.dropFirst(5))
            guard index.tasks[id] != nil else { return false }
            change("마감 정하기") { data in
                data.updateTask(id) { task in
                    let time = task.dueHasTime ? task.dueAt.map { calendar.dateComponents([.hour, .minute], from: $0) } : nil
                    task.dueAt = time.flatMap { calendar.date(bySettingHour: $0.hour ?? 0, minute: $0.minute ?? 0, second: 0, of: day) } ?? calendar.startOfDay(for: day)
                }
            }
            return true
        }
        guard payload.hasPrefix("entry:") else { return false }
        let id = String(payload.dropFirst(6))
        // 끌기 시작한 항목은 화면에 보이던 것이므로 앞뒤로 넉넉한 구간에서 찾으면 된다.
        let window = DateInterval(start: day.addingTimeInterval(-60 * 86_400), end: day.addingTimeInterval(60 * 86_400))
        guard let entry = entries(in: window).first(where: { $0.id == id }), entry.isMovable else { return false }
        move(entry, toDay: day)
        return true
    }
}
