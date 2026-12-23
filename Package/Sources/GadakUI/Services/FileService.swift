import AppKit
import GadakCore
import QuickLookUI

/// 폴더를 훑어 찾은 파일 하나.
nonisolated struct FoundFile: Sendable, Equatable {
    var path: String
    var name: String
    var size: Int64
    var modifiedAt: Date
}

nonisolated struct FolderScan: Sendable, Equatable {
    var files: [FoundFile] = []
    /// 파일이 너무 많아 일부만 읽었는지.
    var isTruncated = false
    var isUnreadable = false
}

/// 디스크 읽기만 한다. 파일을 옮기거나 지우지 않는다.
nonisolated enum FileScanner {
    /// 폴더 하나에서 읽을 최대 파일 수와 깊이. 넘치면 isTruncated로 알린다.
    static let limit = 3000
    static let depth = 4

    private static let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .isPackageKey, .isDirectoryKey]
    /// 개발 폴더 안의 내용물은 업무 파일이 아니다.
    private static let skippedFolders: Set<String> = ["node_modules", "DerivedData", "Pods", "build", "dist"]

    static func scan(_ folder: String) -> FolderScan {
        var result = FolderScan()
        let root = URL(fileURLWithPath: folder)
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder)) != nil,
            let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else {
            result.isUnreadable = true
            return result
        }
        while let url = walker.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: keys)
            if values?.isDirectory == true, values?.isPackage != true {
                if walker.level >= depth || skippedFolders.contains(url.lastPathComponent) { walker.skipDescendants() }
                continue
            }
            // 오피스가 문서를 여는 동안 만드는 잠금 파일(~$)은 뺀다.
            guard !url.lastPathComponent.hasPrefix("~$") else { continue }
            if result.files.count >= limit {
                result.isTruncated = true
                break
            }
            result.files.append(
                FoundFile(
                    path: url.path, name: url.lastPathComponent.precomposedStringWithCanonicalMapping, size: Int64(values?.fileSize ?? 0),
                    modifiedAt: values?.contentModificationDate ?? .distantPast))
        }
        return result
    }

    static func describe(_ path: String) -> FoundFile? {
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
        return FoundFile(
            path: path, name: url.lastPathComponent.precomposedStringWithCanonicalMapping, size: Int64(values.fileSize ?? 0),
            modifiedAt: values.contentModificationDate ?? .distantPast)
    }

    static func bookmark(_ path: String) -> Data? { try? URL(fileURLWithPath: path).bookmarkData() }

    /// 옮기거나 이름을 바꾼 파일을 북마크로 찾아간다.
    static func resolve(_ bookmark: Data) -> String? {
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale),
            FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        return url.path
    }
}

extension Dataset {
    /// 훑은 결과를 파일 목록에 반영한다. 사라진 파일은 지우지 않고 "찾을 수 없음"으로 표시한다.
    mutating func absorb(_ scan: FolderScan, from folder: WatchedFolder, now: Date, bookmark: (String) -> Data?) {
        guard !scan.isUnreadable else { return }
        var byPath: [String: Int] = [:]
        for index in files.indices { if let path = files[index].path { byPath[path] = index } }
        // 슬랙에서 공유됐고 아직 내려받은 사본을 못 찾은 파일.
        var waiting = Dictionary(
            files.indices.filter { files[$0].path == nil && files[$0].slackFileID != nil }.map { (files[$0].name, $0) }, uniquingKeysWith: { first, _ in first })

        let dismissed = Set(scan.files.map(\.path).filter(isDismissed(path:)))
        // 같은 파일을 여러 번 받으면 최근 사본을 쓴다.
        for found in scan.files.sorted(by: { $0.modifiedAt > $1.modifiedAt }) {
            if let index = byPath[found.path] {
                files[index].sizeBytes = found.size
                files[index].modifiedAt = found.modifiedAt
                files[index].isMissing = false
            } else if let index = waiting.removeValue(forKey: found.name) {
                files[index].path = found.path
                files[index].bookmark = bookmark(found.path)
                files[index].sizeBytes = found.size
                byPath[found.path] = index
            } else if folder.importsAll, !dismissed.contains(found.path) {
                files.append(
                    FileItem(
                        projectID: folder.projectID, name: found.name, path: found.path, bookmark: bookmark(found.path), sizeBytes: found.size,
                        modifiedAt: found.modifiedAt, addedAt: now))
                byPath[found.path] = files.count - 1
            }
        }
    }

    /// 자리를 옮긴 파일은 따라가고, 정말 없어진 파일은 표시한다.
    mutating func refreshFilePaths(exists: (String) -> Bool, resolve: (Data) -> String?) {
        for index in files.indices {
            guard let path = files[index].path else { continue }
            if exists(path) {
                files[index].isMissing = false
            } else if let bookmark = files[index].bookmark, let moved = resolve(bookmark), !files.contains(where: { $0.path == moved }) {
                files[index].path = moved
                files[index].name = (moved as NSString).lastPathComponent.precomposedStringWithCanonicalMapping
                files[index].isMissing = false
            } else {
                files[index].isMissing = true
            }
        }
    }
}

/// 폴더 안의 변화를 알려 준다(FSEvents).
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: () -> Void

    init(paths: [String], onChange: @escaping () -> Void) {
        self.onChange = onChange
        guard !paths.isEmpty else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            // 아래에서 메인 큐로 받도록 정했다.
            MainActor.assumeIsolated { watcher.onChange() }
        }
        stream = FSEventStreamCreate(
            nil, callback, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}

/// 스페이스바로 여는 미리보기 창.
final class QuickLook: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLook()
    private var url: URL?

    func show(_ path: String) {
        url = URL(fileURLWithPath: path)
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { url == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { url as NSURL? }
}
