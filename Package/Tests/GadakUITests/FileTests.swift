import Foundation
import GadakCore
import Testing
@testable import GadakUI

@Suite struct FileTests {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "gadak-test-\(UUID().uuidString)", directoryHint: .isDirectory).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func write(_ name: String, _ text: String = "내용") throws -> URL {
        let url = root.appending(path: name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func clean() { try? FileManager.default.removeItem(at: root) }

    @Test func 폴더를_훑어_업무_파일만_담는다() throws {
        defer { clean() }
        _ = try write("시안_v1.pdf")
        _ = try write("안쪽/시안_v2.pdf")
        _ = try write(".숨김")
        _ = try write("~$열린 문서.docx")
        _ = try write("node_modules/x.js")
        let scan = FileScanner.scan(root.path)
        #expect(Set(scan.files.map(\.name)) == ["시안_v1.pdf", "시안_v2.pdf"])
        #expect(!scan.isTruncated && !scan.isUnreadable)
        #expect(FileScanner.scan(root.appending(path: "없는 폴더").path).isUnreadable)
    }

    @Test func 목록에서_뺀_파일은_다시_훑어도_돌아오지_않는다() throws {
        defer { clean() }
        let file = try write("회의록.txt")
        let model = try makeModel(Dataset())
        let folder = WatchedFolder(path: root.path, importsAll: true)
        model.change("폴더") { $0.folders.append(folder) }
        func scan() { model.change("훑기") { $0.absorb(FileScanner.scan(root.path), from: folder, now: .now) { FileScanner.bookmark($0) } } }
        scan()
        #expect(model.data.files.count == 1)
        model.change("빼기") { $0.deleteFile($0.files[0].id) }
        scan()
        #expect(model.data.files.isEmpty)
        // 직접 다시 넣으면 들어온다.
        #expect(model.addFiles([file], projectID: nil) == 1)
        scan()
        #expect(model.data.files.count == 1)
    }

    @Test func 옮기거나_이름을_바꾼_파일을_따라간다() throws {
        defer { clean() }
        let old = try write("초안.txt")
        var data = Dataset()
        data.files = [FileItem(name: "초안.txt", path: old.path, bookmark: FileScanner.bookmark(old.path))]
        let new = root.appending(path: "최종.txt")
        try FileManager.default.moveItem(at: old, to: new)
        data.refreshFilePaths(exists: { FileManager.default.fileExists(atPath: $0) }, resolve: FileScanner.resolve)
        #expect(data.files[0].name == "최종.txt" && !data.files[0].isMissing)
        try FileManager.default.removeItem(at: new)
        data.refreshFilePaths(exists: { FileManager.default.fileExists(atPath: $0) }, resolve: FileScanner.resolve)
        #expect(data.files.count == 1 && data.files[0].isMissing)
    }

    @Test func 슬랙에서_받은_파일은_내려받은_사본과_이어진다() throws {
        defer { clean() }
        _ = try write("배치도.xlsx")
        _ = try write("개인 사진.jpg")
        var data = Dataset()
        data.files = [FileItem(name: "배치도.xlsx", slackFileID: "F1")]
        data.absorb(FileScanner.scan(root.path), from: WatchedFolder(path: root.path, importsAll: false), now: .now) { _ in nil }
        #expect(data.files.count == 1 && data.files[0].isLocal)
    }
}

@Suite struct LaunchTests {
    @Test func 앱을_껐다_켜도_데이터가_남는다() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gadak-launch-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func open() throws -> AppModel {
            try AppModel(
                storage: Storage(path: folder.appending(path: "gadak.sqlite").path), preferences: Preferences(store: UserDefaults(suiteName: "gadak.test.launch")!),
                calendars: CalendarService(samples: [], calendars: []), notifications: NotificationService(isEnabled: false), slack: SlackService(keychain: nil), supportFolder: nil)
        }
        let first = try open()
        first.change("채우기") { $0 = SampleData.dataset() }
        first.change("완료") { $0.updateTask("k1") { $0.status = .done } }
        let second = try open()
        #expect(second.data.threads.count == first.data.threads.count)
        #expect(second.index.tasks["k1"]?.isDone == true)
        #expect(second.index.checklist["k2"]?.map(\.id) == ["c1", "c2", "c3"])
    }

    @Test func 슬랙_앱_설정에는_필요한_권한만_있다() {
        #expect(SlackService.manifest.contains("channels:history") && SlackService.manifest.contains("chat:write"))
        #expect(!SlackService.manifest.contains("admin") && !SlackService.manifest.contains("im:history"))
    }
}
