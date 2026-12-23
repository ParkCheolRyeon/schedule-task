import Foundation

/// 버전만 다른 파일들을 한 묶음으로 본다. `정책서_v2.4.xlsx`와 `정책서_v4.6.xlsx`는 같은 묶음이다.
public struct FileSeries: Equatable, Sendable {
    /// 날짜, 버전, 사본 표시를 뺀 이름.
    public var key: String
    /// 화면에 보여 줄 묶음 이름.
    public var title: String
    public var version: [Int]
    /// 파일 이름에 적힌 날짜(예: 261217).
    public var stamp: String?

    public init(name: String) {
        // 파인더가 주는 이름은 자모가 풀려 있어(NFD) 먼저 합친다.
        let name = name.precomposedStringWithCanonicalMapping
        let ext = (name as NSString).pathExtension
        var stem = (name as NSString).deletingPathExtension

        stem.replace(/\s*\(\d+\)\s*$/, with: "")
        stem.replace(/\s*복사본(?:\s*\d+)?\s*$/, with: "")

        version = []
        if let match = stem.matches(of: /[_\s\-.]?[vV](\d+(?:\.\d+)*)(?![A-Za-z0-9])/).last {
            version = match.1.split(separator: ".").compactMap { Int($0) }
            stem.replaceSubrange(match.range, with: "")
        }
        stamp = nil
        if let match = stem.firstMatch(of: /(^|[_\s\-])(\d{8}|\d{6})(?=$|[_\s\-\[(])/), Self.looksLikeDate(match.2) {
            stamp = String(match.2.suffix(6))
            stem.replaceSubrange(match.range, with: match.1)
        }
        title = stem.replacing(/[_\s\-]{2,}/, with: " ").replacing(/_/, with: " ").trimmingCharacters(in: .init(charactersIn: " _-"))
        if title.isEmpty { title = (name as NSString).deletingPathExtension }
        key = title.lowercased().filter { !$0.isWhitespace } + "." + ext.lowercased()
    }

    private static func looksLikeDate(_ digits: Substring) -> Bool {
        let tail = digits.suffix(4)
        guard let month = Int(tail.prefix(2)), let day = Int(tail.suffix(2)) else { return false }
        return (1...12).contains(month) && (1...31).contains(day)
    }

    /// 메신저나 화면 캡처가 저절로 붙이는 이름. 같은 이름이어도 서로 다른 그림이다.
    private static let automaticNames: Set<String> = ["image", "img", "photo", "video", "screenshot", "untitled", "clipboard", "이미지", "사진", "동영상", "스크린샷", "무제"]
    private var isAutomaticName: Bool { version.isEmpty && Self.automaticNames.contains(title.lowercased()) }

    public var versionLabel: String? {
        version.isEmpty ? stamp : "v" + version.map(String.init).joined(separator: ".")
    }

    /// 새 버전이 앞에 오도록 비교한다. v2.10은 v2.4보다 새 버전이다.
    public static func isNewer(_ lhs: FileItem, _ rhs: FileItem) -> Bool {
        let (left, right) = (FileSeries(name: lhs.name), FileSeries(name: rhs.name))
        if left.version != right.version { return right.version.lexicographicallyPrecedes(left.version) }
        if let a = left.stamp, let b = right.stamp, a != b { return a > b }
        if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt > rhs.modifiedAt }
        return lhs.id < rhs.id
    }

    public struct Stack: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        /// 최신이 맨 앞.
        public var files: [FileItem]
        public var latest: FileItem { files[0] }
    }

    /// 프로젝트가 다르면 이름이 같아도 섞지 않는다. 최근에 바뀐 묶음이 앞에 온다.
    public static func stacks(of files: [FileItem]) -> [Stack] {
        Dictionary(grouping: files) { file in
            let series = FileSeries(name: file.name)
            return series.isAutomaticName ? "file|\(file.id)" : "\(file.projectID ?? "-")|\(series.key)"
        }
            .map { key, files in
                let sorted = files.sorted(by: isNewer)
                return Stack(id: key, title: FileSeries(name: sorted[0].name).title, files: sorted)
            }
            .sorted { lhs, rhs in
                let (left, right) = (lhs.files.map(\.modifiedAt).max()!, rhs.files.map(\.modifiedAt).max()!)
                return left == right ? lhs.id < rhs.id : left > right
            }
    }
}
