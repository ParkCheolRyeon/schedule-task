import Foundation
import GadakCore

/// 화면들이 함께 쓰는 고르기와 묶기.
extension AppModel {
    // MARK: 스레드

    var openThreads: [ThreadItem] { data.threads.filter { $0.state != .done } }
    var myTurnThreads: [ThreadItem] { sorted(data.threads.filter { $0.state == .myTurn }) }

    /// 중요한 것, 오래 기다리게 한 것이 먼저.
    func sorted(_ threads: [ThreadItem]) -> [ThreadItem] {
        threads.sorted {
            if $0.isImportant != $1.isImportant { return $0.isImportant }
            if $0.state == .done, $1.state == .done { return $0.lastActivityAt > $1.lastActivityAt }
            return ($0.lastActivityAt, $0.id) < ($1.lastActivityAt, $1.id)
        }
    }

    func threads(in projectID: RecordID?, _ state: ThreadState) -> [ThreadItem] {
        sorted(data.threads.filter { $0.projectID == projectID && $0.state == state })
    }

    /// 같은 업무 코드를 다루는 다른 스레드. 끝나지 않은 것이 먼저.
    func siblings(of thread: ThreadItem) -> [(code: String, threads: [ThreadItem])] {
        thread.codes.compactMap { code in
            let others = (index.threadsByCode[code] ?? []).filter { $0.id != thread.id }
                .sorted { ($0.state == .done ? 1 : 0, $1.lastActivityAt) < ($1.state == .done ? 1 : 0, $0.lastActivityAt) }
            return others.isEmpty ? nil : (code, others)
        }
    }

    /// 한 줄로 보여 줄 지금 상황.
    func headline(of thread: ThreadItem) -> String {
        if let next = thread.nextAction, !next.isEmpty { return next }
        if let last = index.comments[.thread(thread.id)]?.last(where: { $0.origin == .slack }) {
            let text = SlackText.plain(last.body).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { return "\(last.isMine ? "나" : last.authorName): \(text)" }
        }
        return thread.summary
    }

    // MARK: 할 일

    var mineOpen: [TaskItem] { data.tasks.filter { $0.isMine && !$0.isDone } }

    func sorted(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.sorted {
            let (left, right) = ($0.dueAt ?? .distantFuture, $1.dueAt ?? .distantFuture)
            if $0.isDone != $1.isDone { return !$0.isDone }
            if calendar.startOfDay(for: left) != calendar.startOfDay(for: right) { return left < right }
            if $0.isImportant != $1.isImportant { return $0.isImportant }
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return (left, $0.sortOrder, $0.createdAt, $0.id) < (right, $1.sortOrder, $1.createdAt, $1.id)
        }
    }

    func isLate(_ task: TaskItem) -> Bool { task.isOverdue(now: now, calendar: calendar) }

    var lateTasks: [TaskItem] { sorted(mineOpen.filter { isLate($0) && !isToday($0.dueAt) }) }

    var todayTasks: [TaskItem] {
        sorted(mineOpen.filter { task in
            if isLate(task), !isToday(task.dueAt) { return false }
            return isToday(task.dueAt) || isToday(task.plannedStartAt) || task.status == .doing
        })
    }

    /// 내일부터 7일 안에 마감.
    var comingTasks: [TaskItem] {
        sorted(mineOpen.filter { task in
            guard let due = task.dueAt, task.status != .doing, !isToday(task.plannedStartAt) else { return false }
            return (1...7).contains(clock.days(to: due))
        })
    }

    var followUps: [ThreadItem] {
        sorted(data.threads.filter { thread in
            guard thread.state != .done, thread.state != .myTurn, let day = thread.followUpOn else { return false }
            return clock.days(to: day) <= 0
        })
    }

    private func isToday(_ date: Date?) -> Bool { date.map { calendar.isDate($0, inSameDayAs: now) } ?? false }

    // MARK: 댓글

    var commentsForMe: [Comment] { data.comments.filter(\.needsMe).sorted { $0.createdAt > $1.createdAt } }

    // MARK: 추가

    func add(_ entry: QuickEntry) {
        let title = entry.title.isEmpty ? entry.codes.joined(separator: " ") : entry.title
        guard !title.isEmpty else { return }
        switch entry.kind {
        case .event:
            let day = entry.day ?? calendar.startOfDay(for: now)
            let start = entry.startAt ?? day
            let end = entry.endAt ?? (entry.startAt == nil ? calendar.date(byAdding: .day, value: 1, to: day) ?? day : start.addingTimeInterval(Double(preferences.eventMinutes) * 60))
            saveNewEvent(
                EventItem(
                    projectID: entry.projectID, title: title, startAt: start, endAt: end, isAllDay: entry.startAt == nil, recurrence: entry.recurrence,
                    remindBefore: entry.remindBefore), in: preferences.defaultCalendarID)
        case .task:
            let task = TaskItem(
                projectID: entry.projectID, title: title, codes: entry.codes, status: entry.ownerName == nil ? .todo : .waiting, priority: entry.priority,
                isImportant: entry.isImportant, ownerName: entry.ownerName ?? preferences.myName, isMine: entry.ownerName == nil, dueAt: entry.dueAt,
                dueHasTime: entry.startAt != nil, remindBefore: entry.remindBefore)
            change("할 일 추가") { $0.tasks.append(task) }
            show("할 일에 추가했습니다")
        }
    }

    /// calendarID가 비어 있거나 쓸 수 없으면 가닥 안에 저장한다.
    func saveNewEvent(_ event: EventItem, in calendarID: String) {
        if calendars.access == .granted, let target = calendars.calendars.first(where: { $0.id == calendarID && $0.isWritable }) {
            attempt {
                try calendars.create(
                    .init(
                        title: event.title, start: event.startAt, end: event.endAt, isAllDay: event.isAllDay, location: event.location, notes: event.notes,
                        recurrence: event.recurrence, remindBefore: event.remindBefore), in: target.id)
                show("\(target.title) 캘린더에 추가했습니다")
            }
            reschedule()
        } else {
            change("일정 추가") { $0.events.append(event) }
            show("일정에 추가했습니다")
        }
    }
}
