import GadakCore
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    func openFile(_ file: FileItem) {
        if let path = file.path, !file.isMissing {
            guard NSWorkspace.shared.open(URL(fileURLWithPath: path)) else {
                errorMessage = "이 파일을 열 수 있는 앱이 없습니다."
                return
            }
        } else if let url = slackURL(of: file) {
            NSWorkspace.shared.open(url)
        } else {
            errorMessage = "파일을 찾을 수 없습니다. 옮겼거나 지웠다면 파일을 다시 연결해 주세요."
        }
    }

    func reveal(_ file: FileItem) {
        if let path = file.path { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
    }

    /// 슬랙에만 있는 파일은 공유된 스레드를 연다.
    func slackURL(of file: FileItem) -> URL? {
        let threadIDs = data.fileLinks.filter { $0.fileID == file.id }.compactMap(\.threadID)
        return threadIDs.lazy.compactMap { self.index.threads[$0]?.permalink }.first.flatMap(URL.init)
    }

    /// 없어진 파일 대신 새 위치를 직접 고른다.
    func relocate(_ file: FileItem) {
        let panel = NSOpenPanel()
        panel.message = "\(file.name)의 새 위치를 골라 주세요"
        guard panel.runModal() == .OK, let url = panel.url, let found = FileScanner.describe(url.path) else { return }
        guard !data.files.contains(where: { $0.path == found.path && $0.id != file.id }) else {
            errorMessage = "이미 목록에 있는 파일입니다."
            return
        }
        change("파일 위치 바꾸기") {
            $0.updateFile(file.id) {
                $0.path = found.path
                $0.name = found.name
                $0.bookmark = FileScanner.bookmark(found.path)
                $0.sizeBytes = found.size
                $0.modifiedAt = found.modifiedAt
                $0.isMissing = false
            }
        }
    }

    func pickFolder(projectID: RecordID?, importsAll: Bool, start: FileManager.SearchPathDirectory? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "연결"
        panel.message = importsAll ? "안에 있는 파일을 계속 지켜볼 폴더를 골라 주세요" : "슬랙에서 받은 파일이 저장되는 폴더를 골라 주세요"
        panel.directoryURL = start.flatMap { FileManager.default.urls(for: $0, in: .userDomainMask).first }
        if panel.runModal() == .OK, let url = panel.url { addFolder(url, projectID: projectID, importsAll: importsAll) }
    }

    func pickFiles(projectID: RecordID?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "추가"
        if panel.runModal() == .OK { addFiles(panel.urls, projectID: projectID) }
    }
}

struct FileIcon: View {
    var file: FileItem
    var size: CGFloat

    var body: some View {
        Image(nsImage: icon).resizable().frame(width: size, height: size).opacity(file.isMissing ? 0.4 : 1).accessibilityHidden(true)
    }

    private var icon: NSImage {
        let ext = (file.name as NSString).pathExtension
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)
    }
}

struct FileMenu: View {
    @Environment(AppModel.self) private var model
    var file: FileItem

    var body: some View {
        Button(file.isLocal ? "열기" : "슬랙에서 열기") { model.openFile(file) }
        if let path = file.path, !file.isMissing {
            Button("미리보기") { QuickLook.shared.show(path) }
            Button("Finder에서 보기") { model.reveal(file) }
            Button("경로 복사") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(path, forType: .string)
            }
        }
        if file.isMissing { Button("새 위치 고르기…") { model.relocate(file) } }
        Button(file.isPinned ? "고정 풀기" : "위에 고정") { model.change("파일 고정") { $0.updateFile(file.id) { $0.isPinned.toggle() } } }
        Menu("프로젝트") {
            Button("프로젝트 없음") { model.change("프로젝트 바꾸기") { $0.updateFile(file.id) { $0.projectID = nil } } }
            ForEach(model.activeProjects) { project in Button(project.name) { model.change("프로젝트 바꾸기") { $0.updateFile(file.id) { $0.projectID = project.id } } } }
        }
        Divider()
        Button("목록에서 빼기") { model.change("목록에서 빼기") { $0.deleteFile(file.id) } }
    }
}

struct FilesScreen: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var place = Place.all
    @State private var projectID: RecordID?
    @State private var expanded: Set<String> = []
    @State private var isTargeted = false
    @State private var showsFolders = false

    enum Place { case all, local, slack }

    var body: some View {
        let stacks = self.stacks
        VStack(spacing: 0) {
            ScreenHeader(title: "파일") {
                TextField("이름으로 찾기", text: $query, prompt: .hint("이름으로 찾기")).accessibilityLabel("이름으로 찾기").fieldBox().frame(width: 170)
                SegmentPicker(selection: $place, options: [(.all, "전체"), (.local, "이 맥"), (.slack, "슬랙")])
                Picker("프로젝트", selection: $projectID) {
                    Text("모든 프로젝트").tag(RecordID?.none)
                    ForEach(model.activeProjects) { Text($0.name).tag(Optional($0.id)) }
                }
                .labelsHidden().fixedSize()
                Button("폴더 \(model.data.folders.count)개") { showsFolders = true }.buttonStyle(SolidButtonStyle())
                    .popover(isPresented: $showsFolders, arrowEdge: .bottom) { FolderList().frame(width: 400) }
                Button("파일 추가") { model.pickFiles(projectID: projectID) }.buttonStyle(SolidButtonStyle(kind: .primary))
            }
            if model.data.files.isEmpty {
                EmptyState("아직 파일이 없습니다", symbol: "folder", message: "파일을 끌어다 놓거나 폴더를 연결하세요. 이름에 버전이 붙은 파일은 최신 버전 하나로 묶어 보여 줍니다.") {
                    Button("폴더 연결") { model.pickFolder(projectID: nil, importsAll: true) }.buttonStyle(SolidButtonStyle(kind: .primary))
                    Button("다운로드 폴더 연결") { model.pickFolder(projectID: nil, importsAll: false, start: .downloadsDirectory) }.buttonStyle(SolidButtonStyle())
                }
            } else if stacks.isEmpty {
                EmptyState("맞는 파일이 없습니다", symbol: "magnifyingglass", message: "검색어나 위의 조건을 바꿔 보세요.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(stacks) { stack in
                            FileStackRow(stack: stack, isExpanded: expanded.contains(stack.id)) {
                                withAnimation(.snappy(duration: 0.2)) { if expanded.remove(stack.id) == nil { expanded.insert(stack.id) } }
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
        }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: Radius.panel).fill(Palette.accent.opacity(0.08)).strokeBorder(Palette.accent, lineWidth: 2)
                    .overlay { Text("여기에 놓으면 목록에 추가됩니다").style(.heading, Palette.accent) }.padding(12).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in drop(urls) } isTargeted: { isTargeted = $0 }
    }

    private var stacks: [FileSeries.Stack] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let files = model.data.files.filter { file in
            (projectID == nil || file.projectID == projectID) && (query.isEmpty || file.name.localizedStandardContains(query))
                && (place == .all || (place == .local) == file.isLocal)
        }
        let stacks = FileSeries.stacks(of: files)
        return stacks.filter { $0.files.contains(where: \.isPinned) } + stacks.filter { !$0.files.contains(where: \.isPinned) }
    }

    private func drop(_ urls: [URL]) -> Bool {
        let local = urls.filter(\.isFileURL)
        for folder in local where folder.hasDirectoryPath { model.addFolder(folder, projectID: projectID, importsAll: true) }
        let files = local.filter { !$0.hasDirectoryPath }
        return model.addFiles(files, projectID: projectID) > 0 || files.count < local.count
    }
}

private struct FileStackRow: View {
    @Environment(AppModel.self) private var model
    var stack: FileSeries.Stack
    var isExpanded: Bool
    var toggle: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            line(stack.latest, title: stack.title, isLatest: true)
            if isExpanded { ForEach(stack.files.dropFirst()) { line($0, title: $0.name, isLatest: false).padding(.leading, 34) } }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1).padding(.leading, 48) }
    }

    private func line(_ file: FileItem, title: String, isLatest: Bool) -> some View {
        let isSelected = model.selection == .file(file.id)
        return HStack(spacing: 12) {
            FileIcon(file: file, size: isLatest ? 28 : 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if file.isPinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Palette.faint) }
                    Text(title).style(isLatest ? .strong : .body, file.isMissing ? Palette.fainter : Palette.ink).lineLimit(1).truncationMode(.middle)
                    if let label = FileSeries(name: file.name).versionLabel { Text(label).style(.tiny, isLatest ? Palette.accent : Palette.faint).monospacedDigit() }
                }
                if isLatest {
                    HStack(spacing: 6) {
                        if let project = model.project(file.projectID) { Text(project.name).style(.small, project.dye.color) }
                        Text(place(of: file)).style(.small, file.isMissing ? Palette.signal : Palette.faint).lineLimit(1).truncationMode(.head)
                    }
                }
            }
            Spacer(minLength: 8)
            if isLatest, stack.files.count > 1 {
                Button(isExpanded ? "이전 버전 접기" : "이전 버전 \(stack.files.count - 1)개", action: toggle).buttonStyle(.plain).style(.smallStrong, Palette.accent)
            }
            Text(file.sizeBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "").style(.small, Palette.fainter).monospacedDigit().frame(width: 64, alignment: .trailing)
            Text(model.clock.ago(file.modifiedAt)).style(.small, Palette.faint).monospacedDigit().frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, 10).frame(minHeight: isLatest ? 50 : 32)
        .contentShape(.rect)
        .background(isSelected ? Palette.selected : .clear, in: .rect(cornerRadius: Radius.block))
        .modifier(HoverFill(isEnabled: !isSelected))
        .onTapGesture(count: 2) { model.openFile(file) }
        .simultaneousGesture(TapGesture().onEnded { model.select(.file(file.id)) })
        .contextMenu { FileMenu(file: file) }
        .modifier(FileDrag(path: file.isMissing ? nil : file.path))
        .accessibilityElement(children: .combine)
    }

    private func place(of file: FileItem) -> String {
        guard let path = file.path else { return "슬랙에만 있음" + (file.sharedBy.map { ", \($0) 님 공유" } ?? "") }
        if file.isMissing { return "찾을 수 없음, 옮겼거나 지운 파일" }
        return ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
    }
}

/// 이 맥에 있는 파일은 다른 앱으로 끌어다 쓸 수 있다.
private struct FileDrag: ViewModifier {
    var path: String?
    func body(content: Content) -> some View {
        if let path { content.draggable(URL(fileURLWithPath: path)) } else { content }
    }
}

private struct FolderList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("연결한 폴더") {
                Button("다시 훑기") { model.refreshFiles() }.buttonStyle(.plain).style(.smallStrong, Palette.accent)
            }
            if model.data.folders.isEmpty { Text("폴더를 연결하면 안의 파일이 바뀔 때마다 목록도 바뀝니다.").style(.body, Palette.faint) }
            ForEach(model.data.folders) { folder in
                HStack(spacing: 8) {
                    Image(systemName: "folder").foregroundStyle(model.project(folder.projectID).tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text((folder.path as NSString).abbreviatingWithTildeInPath).style(.strong).lineLimit(1).truncationMode(.head)
                        Text(model.folderNotices[folder.id] ?? (folder.importsAll ? "모든 파일" : "슬랙에서 받은 파일만")).style(.small, model.folderNotices[folder.id] == nil ? Palette.faint : Palette.signal)
                    }
                    Spacer()
                    ProjectMenu(selection: folder.projectID) { id in
                        model.change("폴더 프로젝트 바꾸기") { data in
                            if let index = data.folders.firstIndex(where: { $0.id == folder.id }) { data.folders[index].projectID = id }
                        }
                    }
                    IconButton(name: "연결 끊기", symbol: "xmark") { model.change("폴더 연결 끊기") { data in data.folders.removeAll { $0.id == folder.id } } }
                }
            }
            HStack {
                Button("폴더 연결") { model.pickFolder(projectID: nil, importsAll: true) }.buttonStyle(SolidButtonStyle(kind: .primary))
                Button("다운로드 폴더 연결") { model.pickFolder(projectID: nil, importsAll: false, start: .downloadsDirectory) }.buttonStyle(SolidButtonStyle())
                    .help("슬랙에서 공유된 파일과 이름이 같은 사본만 찾아 연결합니다")
            }
        }
        .padding(16)
    }
}

/// 파일 상세: 미리보기와 연결된 스레드, 할 일.
struct FileDetail: View {
    @Environment(AppModel.self) private var model
    var file: FileItem
    @State private var thumbnail: NSImage?

    var body: some View {
        let links = model.data.fileLinks.filter { $0.fileID == file.id }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().scaledToFit().clipShape(.rect(cornerRadius: 4)).shadow(color: .black.opacity(0.12), radius: 5, y: 2)
                    } else {
                        FileIcon(file: file, size: 72)
                    }
                }
                .frame(maxWidth: .infinity).frame(height: 190)
                .padding(12)
                .background(Palette.sunken, in: .rect(cornerRadius: Radius.panel))
                Text(file.name).style(.title).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(file.isLocal && !file.isMissing ? "열기" : "슬랙에서 열기") { model.openFile(file) }.buttonStyle(SolidButtonStyle(kind: .primary))
                    if let path = file.path, !file.isMissing {
                        Button("미리보기") { QuickLook.shared.show(path) }.buttonStyle(SolidButtonStyle()).keyboardShortcut("y").help("미리보기 (⌘Y)")
                        Button("Finder") { model.reveal(file) }.buttonStyle(SolidButtonStyle())
                    }
                    if file.isMissing { Button("새 위치 고르기") { model.relocate(file) }.buttonStyle(SolidButtonStyle()) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    DetailLine("프로젝트") { ProjectMenu(selection: file.projectID) { id in model.change("프로젝트 바꾸기") { $0.updateFile(file.id) { $0.projectID = id } } } }
                    DetailLine("바뀐 때") { Text(model.clock.moment(file.modifiedAt)).style(.body) }
                    if let size = file.sizeBytes { DetailLine("크기") { Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)).style(.body) } }
                    if let sharer = file.sharedBy { DetailLine("공유") { Text("\(sharer) 님이 슬랙에서").style(.body) } }
                    if let path = file.path { DetailLine("위치") { Text((path as NSString).abbreviatingWithTildeInPath).style(.small, Palette.faint).textSelection(.enabled) } }
                }
                if !links.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        SectionTitle("연결된 곳", count: links.count)
                        ForEach(links) { link in
                            if let thread = link.threadID.flatMap({ model.index.threads[$0] }) {
                                CompactLine(title: thread.title, detail: model.clock.ago(thread.lastActivityAt)) { Knot(state: thread.state, tint: model.project(thread.projectID).tint) } open: { model.open(.thread(thread.id)) }
                            } else if let task = link.taskID.flatMap({ model.index.tasks[$0] }) {
                                CompactLine(title: task.title, detail: model.clock.due(task) ?? "", isDone: task.isDone) { ProjectDot(project: model.project(task.projectID)) } open: { model.open(.task(task.id)) }
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .task(id: file.path) {
            thumbnail = nil
            guard let path = file.path, !file.isMissing else { return }
            let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: CGSize(width: 320, height: 190), scale: 2, representationTypes: .thumbnail)
            thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}
