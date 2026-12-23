import AppKit
import GadakCore
import Observation
import UserNotifications

/// macOS 알림. 데이터가 바뀌면 예약을 통째로 다시 계산해 갈아 끼운다.
@Observable
final class NotificationService: NSObject {
    enum Access { case notAsked, granted, denied, unavailable }

    enum Response {
        case open(kind: PlannedNotification.Kind, targetID: String?)
        case complete(taskID: String)
        case openThread(String)
    }

    private(set) var access: Access = .notAsked
    private(set) var scheduledCount = 0
    @ObservationIgnored var onResponse: ((Response) -> Void)?
    @ObservationIgnored private var pending: Task<Void, Never>?

    /// 앱 번들 밖(테스트, 명령줄)에서는 알림 센터를 만들 수 없다.
    @ObservationIgnored private let center: UNUserNotificationCenter?

    private enum Category {
        static let task = "task"
        static let thread = "thread"
        static let plain = "plain"
    }

    private enum Action {
        static let complete = "complete"
        static let snooze = "snooze"
    }

    /// 미루기 버튼이 뒤로 미는 시간(분).
    private static let snoozeMinutes = 10

    init(isEnabled: Bool) {
        center = isEnabled && Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
        super.init()
        guard let center else {
            access = .unavailable
            return
        }
        center.delegate = self
        let snooze = UNNotificationAction(identifier: Action.snooze, title: "\(Self.snoozeMinutes)분 뒤 다시 알림")
        let complete = UNNotificationAction(identifier: Action.complete, title: "완료")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Category.task, actions: [complete, snooze], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.thread, actions: [snooze], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.plain, actions: [snooze], intentIdentifiers: []),
        ])
        Task { await refreshAccess() }
    }

    func refreshAccess() async {
        guard let center else { return }
        let status = await center.notificationSettings().authorizationStatus
        access =
            switch status {
            case .authorized, .provisional: .granted
            case .notDetermined: .notAsked
            default: .denied
            }
    }

    func requestAccess() async {
        guard let center else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        await refreshAccess()
    }

    /// 짧은 시간에 여러 번 불려도 마지막 계획만 예약한다.
    func schedule(_ plan: @escaping () -> [PlannedNotification]) {
        guard let center else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self, self.access == .granted else { return }
            let plan = plan()
            let wanted = Set(plan.map(\.id))
            // 미뤄 둔 알림(snooze-)과 즉시 알림은 계획에 없어도 지우지 않는다.
            let existing = await center.pendingNotificationRequests().map(\.identifier).filter { !$0.hasPrefix("snooze-") }
            guard !Task.isCancelled else { return }
            center.removePendingNotificationRequests(withIdentifiers: existing.filter { !wanted.contains($0) })
            for item in plan {
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: item.fireAt)
                let request = UNNotificationRequest(
                    identifier: item.id, content: Self.content(item.title, item.body, kind: item.kind, targetID: item.targetID),
                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                try? await center.add(request)
            }
            self.scheduledCount = plan.count
        }
    }

    /// 새로 내 차례가 된 스레드를 바로 알린다.
    func announceTurn(threadID: String, title: String, body: String) {
        guard let center, access == .granted else { return }
        let content = Self.content(title, body, kind: .followUp, targetID: threadID)
        content.subtitle = "내 차례가 됐습니다"
        center.add(UNNotificationRequest(identifier: "turn-\(threadID)-\(Date.now.timeIntervalSince1970)", content: content, trigger: nil))
    }

    func sendTest() {
        guard let center else { return }
        let content = Self.content("알림이 잘 도착했습니다", "일정과 마감, 스레드를 이렇게 알려 드립니다.", kind: .briefing, targetID: nil)
        center.add(UNNotificationRequest(identifier: "test-\(UUID().uuidString)", content: content, trigger: nil))
    }

    func setBadge(_ count: Int) {
        guard let center, access == .granted else { return }
        center.setBadgeCount(count)
    }

    private static func content(_ title: String, _ body: String, kind: PlannedNotification.Kind, targetID: String?) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = kind.rawValue
        content.categoryIdentifier =
            switch kind {
            case .task: Category.task
            case .followUp: Category.thread
            case .event, .briefing: Category.plain
            }
        var info = ["kind": kind.rawValue]
        info["target"] = targetID
        content.userInfo = info
        return content
    }

    static func openSystemSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    private func handle(action: String, kind: String?, target: String?, title: String, body: String, category: String) {
        switch action {
        case Action.complete:
            if let target { onResponse?(.complete(taskID: target)) }
        case Action.snooze:
            guard let center, let kind = kind.flatMap(PlannedNotification.Kind.init) else { return }
            let content = Self.content(title, body, kind: kind, targetID: target)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(Self.snoozeMinutes) * 60, repeats: false)
            center.add(UNNotificationRequest(identifier: "snooze-\(UUID().uuidString)", content: content, trigger: trigger))
        case UNNotificationDefaultActionIdentifier:
            guard let kind = kind.flatMap(PlannedNotification.Kind.init) else { return }
            onResponse?(.open(kind: kind, targetID: target))
        default: break
        }
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        let (action, kind, target) = (response.actionIdentifier, content.userInfo["kind"] as? String, content.userInfo["target"] as? String)
        let (title, body, category) = (content.title, content.body, content.categoryIdentifier)
        await handle(action: action, kind: kind, target: target, title: title, body: body, category: category)
    }
}
