import GadakCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @AppStorage("detailWidth") private var detailWidth = 380.0

    static let sidebarWidth = 214.0

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            Sidebar()
                .padding(.top, 36)
                .frame(width: Self.sidebarWidth)
                .background(Palette.sunken.opacity(0.7))
                .overlay(alignment: .trailing) { Rectangle().fill(Palette.line).frame(width: 1) }
            screen.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 8).clipped()
            if model.selection != nil {
                DetailPane(width: $detailWidth).transition(.move(edge: .trailing))
            }
        }
        .animation(.snappy(duration: 0.24), value: model.selection == nil)
        .background(Palette.canvas)
        .overlay { OverlayHost() }
        .overlay(alignment: .bottom) { ToastView() }
        .ignoresSafeArea(edges: .top)
        .onAppear { model.undoManager = undoManager }
        .onChange(of: undoManager) { model.undoManager = undoManager }
        .alert("확인해 주세요", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }), presenting: model.errorMessage) { _ in
            Button("확인", role: .cancel) {}
        } message: { Text($0) }
    }

    @ViewBuilder private var screen: some View {
        switch model.screen {
        case .today: TodayScreen()
        case .calendar: CalendarScreen()
        case .threads: ThreadsScreen()
        case .tasks: TasksScreen()
        case .comments: CommentsScreen()
        case .files: FilesScreen()
        case .project(let id): if let project = model.project(id) { ProjectScreen(project: project).id(id) }
        }
    }
}

/// 오른쪽 상세 패널. 왼쪽 가장자리를 끌어 폭을 바꾼다.
private struct DetailPane: View {
    @Environment(AppModel.self) private var model
    @Binding var width: Double
    @State private var startWidth: Double?

    private static let widths = 320.0...560.0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text(kind).style(.small, Palette.faint)
                Spacer()
                if case .thread(let id) = model.selection, let thread = model.index.threads[id] {
                    IconButton(name: thread.isImportant ? "중요 표시 빼기" : "중요 표시", symbol: thread.isImportant ? "star.fill" : "star", color: thread.isImportant ? Dye.chija.color : Palette.faint) {
                        model.change("중요 표시") { $0.updateThread(id) { $0.isImportant.toggle() } }
                    }
                }
                Menu { menu } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 26).help("더 보기")
                IconButton(name: "닫기", symbol: "xmark") { model.selection = nil }
                    // 위에 창이 떠 있으면 Esc는 그 창이 받는다.
                    .keyboardShortcut(model.overlay == nil ? .cancelAction : nil)
            }
            .padding(.leading, 18).padding(.trailing, 10).frame(height: 44)
            content.frame(maxHeight: .infinity)
        }
        .frame(width: min(max(width, Self.widths.lowerBound), Self.widths.upperBound))
        .background(Palette.canvas)
        .overlay(alignment: .leading) {
            Rectangle().fill(Palette.line).frame(width: 1)
                .overlay {
                    Color.clear.frame(width: 9).contentShape(.rect).pointerStyle(.columnResize)
                        .gesture(
                            DragGesture(coordinateSpace: .global)
                                .onChanged { value in
                                    let base = startWidth ?? width
                                    startWidth = base
                                    width = min(max(base - value.translation.width, Self.widths.lowerBound), Self.widths.upperBound)
                                }
                                .onEnded { _ in startWidth = nil })
                }
        }
    }

    private var kind: String {
        switch model.selection {
        case .thread: "스레드"
        case .task: "할 일"
        case .file: "파일"
        case nil: ""
        }
    }

    @ViewBuilder private var content: some View {
        switch model.selection {
        case .thread(let id): if let thread = model.index.threads[id] { ThreadDetail(thread: thread) }
        case .task(let id): if let task = model.index.tasks[id] { TaskDetail(task: task) }
        case .file(let id): if let file = model.data.file(id) { FileDetail(file: file).id(id) }
        case nil: EmptyView()
        }
    }

    @ViewBuilder private var menu: some View {
        switch model.selection {
        case .thread(let id): if let thread = model.index.threads[id] { ThreadMenu(thread: thread) }
        case .task(let id): if let task = model.index.tasks[id] { TaskMenu(task: task) }
        case .file(let id): if let file = model.data.file(id) { FileMenu(file: file) }
        case nil: EmptyView()
        }
    }
}

/// 화면 위에 뜨는 입력창과 안내.
private struct OverlayHost: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let overlay = model.overlay {
            ZStack(alignment: .top) {
                Color.black.opacity(0.22).contentShape(.rect).onTapGesture { if overlay != .welcome { close() } }
                panel(overlay)
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.28), radius: 28, y: 12)
                    .padding(.top, overlay == .quickAdd || overlay == .search ? 110 : 60).padding(.horizontal, 40).padding(.bottom, 40)
            }
            .background {
                if overlay == .quickAdd || overlay == .search { Button("닫기", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
            }
        }
    }

    private func close() { model.overlay = nil }

    @ViewBuilder private func panel(_ overlay: Overlay) -> some View {
        switch overlay {
        case .quickAdd: QuickAddField(isLarge: true) { close() }.frame(maxWidth: 620)
        case .search: SearchPalette { close() }.frame(maxWidth: 620)
        case .importMessage: ImportSheet { close() }.frame(maxWidth: 860, maxHeight: 640)
        case .newProject: ProjectEditor(project: nil) { close() }.background(Palette.canvas, in: .rect(cornerRadius: Radius.sheet))
        case .welcome: WelcomeView { close() }.frame(maxWidth: 560)
        }
    }
}

private struct ToastView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let toast = model.toast {
                Text(toast.text).style(.strong, Palette.canvas).padding(.horizontal, 16).frame(minHeight: 36)
                    .background(Palette.ink, in: .capsule).padding(.bottom, 22)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)).id(toast.id)
                    .task(id: toast.id) {
                        AccessibilityNotification.Announcement(toast.text).post()
                        try? await Task.sleep(for: .seconds(2.6))
                        if !Task.isCancelled, model.toast?.id == toast.id { model.toast = nil }
                    }
            }
        }
        .animation(.snappy(duration: 0.25), value: model.toast)
    }
}
