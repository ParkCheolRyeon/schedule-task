import Foundation
import GadakCore
import Observation

/// 사용자가 설정에서 바꾸는 값. 기본값은 모두 `Defaults` 한곳에 둔다.
@Observable
public final class Preferences {
    enum Defaults {
        static let briefingMinute = 9 * 60
        static let eventLead = 10
        static let taskLead = 60
        static let eventMinutes = 60
        static let workdayStart = 9
        static let workdayEnd = 18
        static let slackLookbackDays = 45
        static let slackSyncMinutes = 5
    }

    @ObservationIgnored private let store: UserDefaults

    public init(store: UserDefaults) {
        self.store = store
        func value<T>(_ key: Key, _ fallback: T) -> T { store.object(forKey: key.rawValue) as? T ?? fallback }
        myName = value(.myName, "")
        startsOnMonday = value(.startsOnMonday, true)
        workdayStart = value(.workdayStart, Defaults.workdayStart)
        workdayEnd = value(.workdayEnd, Defaults.workdayEnd)
        eventMinutes = value(.eventMinutes, Defaults.eventMinutes)
        isBriefingOn = value(.isBriefingOn, true)
        briefingMinute = value(.briefingMinute, Defaults.briefingMinute)
        skipsWeekendBriefing = value(.skipsWeekendBriefing, true)
        eventLead = value(.eventLead, Defaults.eventLead)
        taskLead = value(.taskLead, Defaults.taskLead)
        notifiesFollowUps = value(.notifiesFollowUps, true)
        notifiesTurns = value(.notifiesTurns, true)
        hiddenCalendarIDs = Set(value(.hiddenCalendarIDs, [String]()))
        defaultCalendarID = value(.defaultCalendarID, "")
        showsTasksInCalendar = value(.showsTasksInCalendar, true)
        slackLookbackDays = value(.slackLookbackDays, Defaults.slackLookbackDays)
        slackSyncMinutes = value(.slackSyncMinutes, Defaults.slackSyncMinutes)
        isHotKeyOn = value(.isHotKeyOn, true)
        hasFinishedWelcome = value(.hasFinishedWelcome, false)
    }

    private enum Key: String {
        case myName, startsOnMonday, workdayStart, workdayEnd, eventMinutes, isBriefingOn, briefingMinute, skipsWeekendBriefing, eventLead, taskLead
        case notifiesFollowUps, notifiesTurns, hiddenCalendarIDs, defaultCalendarID, showsTasksInCalendar, slackLookbackDays, slackSyncMinutes, isHotKeyOn
        case hasFinishedWelcome
    }

    private func save(_ key: Key, _ value: Any) { store.set(value, forKey: key.rawValue) }

    /// 공지 글에서 내 몫을 골라낼 때 쓰는 이름.
    public var myName: String { didSet { save(.myName, myName) } }
    public var startsOnMonday: Bool { didSet { save(.startsOnMonday, startsOnMonday) } }
    public var workdayStart: Int { didSet { save(.workdayStart, workdayStart) } }
    public var workdayEnd: Int { didSet { save(.workdayEnd, workdayEnd) } }
    public var eventMinutes: Int { didSet { save(.eventMinutes, eventMinutes) } }

    public var isBriefingOn: Bool { didSet { save(.isBriefingOn, isBriefingOn) } }
    public var briefingMinute: Int { didSet { save(.briefingMinute, briefingMinute) } }
    public var skipsWeekendBriefing: Bool { didSet { save(.skipsWeekendBriefing, skipsWeekendBriefing) } }
    /// 음수면 알리지 않는다.
    public var eventLead: Int { didSet { save(.eventLead, eventLead) } }
    public var taskLead: Int { didSet { save(.taskLead, taskLead) } }
    public var notifiesFollowUps: Bool { didSet { save(.notifiesFollowUps, notifiesFollowUps) } }
    public var notifiesTurns: Bool { didSet { save(.notifiesTurns, notifiesTurns) } }

    public var hiddenCalendarIDs: Set<String> { didSet { save(.hiddenCalendarIDs, hiddenCalendarIDs.sorted()) } }
    /// 새 일정을 넣을 캘린더. 비어 있으면 가닥 안에만 저장한다.
    public var defaultCalendarID: String { didSet { save(.defaultCalendarID, defaultCalendarID) } }
    public var showsTasksInCalendar: Bool { didSet { save(.showsTasksInCalendar, showsTasksInCalendar) } }

    public var slackLookbackDays: Int { didSet { save(.slackLookbackDays, slackLookbackDays) } }
    public var slackSyncMinutes: Int { didSet { save(.slackSyncMinutes, slackSyncMinutes) } }
    public var isHotKeyOn: Bool { didSet { save(.isHotKeyOn, isHotKeyOn) } }
    public var hasFinishedWelcome: Bool { didSet { save(.hasFinishedWelcome, hasFinishedWelcome) } }

    var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = startsOnMonday ? 2 : 1
        return calendar
    }

    var notificationRules: NotificationRules {
        NotificationRules(
            briefingMinute: briefingMinute, isBriefingOn: isBriefingOn, skipsWeekendBriefing: skipsWeekendBriefing,
            defaultEventLead: eventLead < 0 ? nil : eventLead, defaultTaskLead: taskLead < 0 ? nil : taskLead, notifiesFollowUps: notifiesFollowUps)
    }
}
