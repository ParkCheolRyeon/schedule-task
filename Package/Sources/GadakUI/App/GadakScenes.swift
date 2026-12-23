import AppKit
import GadakCore
import SwiftUI

/// 앱 전체의 창과 메뉴. 앱 타깃은 이 Scene 하나만 띄운다.
public struct GadakScenes: Scene {
    static let mainWindow = "main"
    let launch: Launch

    public init(launch: Launch) { self.launch = launch }

    public var body: some Scene {
        Window("가닥", id: Self.mainWindow) {
            LaunchView(launch: launch)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 840)
        .windowResizability(.contentMinSize)
        .commands { if case .ready(let model) = launch.result { GadakCommands(model: model) } }

        Settings {
            if case .ready(let model) = launch.result { SettingsView().environment(model).koreanClock() }
        }

        MenuBarExtra {
            if case .ready(let model) = launch.result { MenuBarView().environment(model).koreanClock() } else { Text("데이터를 열지 못했습니다").padding() }
        } label: {
            MenuBarLabel(launch: launch)
        }
        .menuBarExtraStyle(.window)
    }
}

private func showWindow(_ openWindow: OpenWindowAction) {
    openWindow(id: GadakScenes.mainWindow)
    NSApp.activate()
}

private struct MenuBarLabel: View {
    var launch: Launch
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // 메뉴 막대 아이콘은 앱이 떠 있는 동안 늘 있으므로 여기서 창을 여는 방법을 넘겨받는다.
        HStack(spacing: 3) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
            if case .ready(let model) = launch.result, !model.myTurnThreads.isEmpty { Text("\(model.myTurnThreads.count)") }
        }
        .accessibilityLabel("가닥")
        .onAppear {
            guard case .ready(let model) = launch.result else { return }
            model.showMainWindow = { showWindow(openWindow) }
        }
    }
}

/// 데이터를 여는 데 성공했는지. 실패하면 이유와 백업 위치를 보여 준다.
@Observable
public final class Launch {
    enum Result {
        case ready(AppModel)
        case failed(reason: String, folder: URL?)
    }

    let result: Result

    /// 앱을 켤 때 쓰는 진짜 데이터. `GADAK_DATA_DIR`이 있으면 그 폴더와 별도 설정을 쓴다(점검용).
    public init() {
        Fonts.register()
        let override = ProcessInfo.processInfo.environment["GADAK_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let folder = override ?? URL.applicationSupportDirectory.appending(path: "Gadak", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let defaults = override == nil ? UserDefaults.standard : UserDefaults(suiteName: "gadak.override") ?? .standard
            let preferences = Preferences(store: defaults)
            let keychain = override == nil ? Keychain(service: Bundle.main.bundleIdentifier ?? "gadak", account: "slack-token") : nil
            let model = try AppModel(
                storage: Storage(path: folder.appending(path: "gadak.sqlite").path), preferences: preferences, calendars: CalendarService(),
                notifications: NotificationService(isEnabled: Bundle.main.bundleIdentifier != nil), slack: SlackService(keychain: keychain), supportFolder: folder)
            if !preferences.hasFinishedWelcome { model.overlay = .welcome }
            result = .ready(model)
        } catch {
            result = .failed(reason: error.localizedDescription, folder: folder)
        }
    }

    public func start(openQuickPanel: @escaping () -> Void) {
        guard case .ready(let model) = result else { return }
        model.openQuickPanel = openQuickPanel
        model.start()
    }

    public func didBecomeActive() { if case .ready(let model) = result { model.didBecomeActive() } }
    public func showMainWindow() { if case .ready(let model) = result { model.showMainWindow?() } }

    /// 단축키로 여는 입력 패널의 내용.
    func quickPanel(close: @escaping () -> Void) -> AnyView? {
        guard case .ready(let model) = result else { return nil }
        return AnyView(QuickAddField(isLarge: true, onAdd: close).frame(width: 620).environment(model).koreanClock())
    }
}

private struct LaunchView: View {
    var launch: Launch
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        switch launch.result {
        case .ready(let model):
            RootView().environment(model).koreanClock().frame(minWidth: 1000, minHeight: 620)
                .onAppear { model.showMainWindow = { showWindow(openWindow) } }
        case .failed(let reason, let folder):
            EmptyState("데이터를 열지 못했습니다", symbol: "externaldrive.badge.exclamationmark", message: "\(reason)\n\n데이터 폴더의 Backups 안에 매일 만든 사본이 있습니다. gadak.sqlite를 다른 이름으로 옮기고 사본을 그 자리에 두면 복구됩니다.") {
                if let folder { Button("데이터 폴더 열기") { NSWorkspace.shared.open(folder) }.buttonStyle(SolidButtonStyle(kind: .primary)) }
            }
            .frame(minWidth: 700, minHeight: 460)
            .background(Palette.canvas)
        }
    }
}

struct GadakCommands: Commands {
    var model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("빠른 추가") { show(.quickAdd) }.keyboardShortcut("n")
            Button("공지 글에서 가져오기") { show(.importMessage) }.keyboardShortcut("v", modifiers: [.command, .shift])
            Button("새 프로젝트") { show(.newProject) }.keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button("모두 찾기") { show(.search) }.keyboardShortcut("k")
        }
        CommandGroup(before: .sidebar) {
            screen("오늘", .today, "1")
            screen("캘린더", .calendar, "2")
            screen("스레드", .threads, "3")
            screen("할 일", .tasks, "4")
            screen("댓글", .comments, "5")
            screen("파일", .files, "6")
            Divider()
            Button("지금 동기화") { Task { await model.syncSlack() } }.keyboardShortcut("r").disabled(!model.slack.isConnected)
            Divider()
        }
        CommandGroup(replacing: .help) {
            Button("시작 안내 다시 보기") { show(.welcome) }
        }
    }

    private func screen(_ title: String, _ screen: Screen, _ key: KeyEquivalent) -> some View {
        Button(title) {
            model.showMainWindow?()
            model.screen = screen
        }
        .keyboardShortcut(key)
    }

    private func show(_ overlay: Overlay) {
        model.showMainWindow?()
        model.overlay = overlay
    }
}

/// 어디서나 ⌃⌥Space로 여는 입력 패널. 쓰던 앱을 앞에 둔 채로 뜬다.
public final class QuickPanel: NSPanel {
    /// 패널 왼쪽 위 모서리
    private var top = NSPoint.zero

    public init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 620, height: 64), styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView], backing: .buffered, defer: true)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override public var canBecomeKey: Bool { true }

    /// 해석 결과가 나타나 높이가 바뀌어도 입력칸 자리는 그대로 두고 아래로만 늘어난다.
    override public func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var frame = frameRect
        if isVisible { frame.origin = NSPoint(x: top.x, y: top.y - frame.height) }
        super.setFrame(frame, display: flag)
    }

    override public func cancelOperation(_ sender: Any?) { orderOut(nil) }

    override public func resignKey() {
        super.resignKey()
        orderOut(nil)
    }

    public func toggle(_ launch: Launch) {
        guard !isVisible else { return orderOut(nil) }
        guard let content = launch.quickPanel(close: { [weak self] in self?.orderOut(nil) }) else { return }
        let host = NSHostingController(rootView: content)
        host.sizingOptions = .preferredContentSize
        contentViewController = host
        if let frame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            top = NSPoint(x: frame.midX - 310, y: frame.maxY - frame.height * 0.22)
            setFrameTopLeftPoint(top)
        }
        makeKeyAndOrderFront(nil)
    }
}

/// 앱이 켜지고 꺼질 때의 일을 맡는다.
public final class GadakAppDelegate: NSObject, NSApplicationDelegate {
    public let launch = Launch()
    private lazy var panel = QuickPanel()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        launch.start { [weak self] in
            guard let self else { return }
            panel.toggle(launch)
        }
    }

    public func applicationDidBecomeActive(_ notification: Notification) { launch.didBecomeActive() }

    /// 창을 닫아도 알림과 단축키를 위해 계속 떠 있는다.
    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { launch.showMainWindow() }
        return true
    }
}
