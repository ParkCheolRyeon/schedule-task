import AppKit
import GadakUI
import SwiftUI

// 화면을 PNG로 뽑는다. 창은 화면 밖에 두고 앞으로 가져오지 않는다.
// 사용: gadak-snapshot <저장할 폴더> [light|dark|both] [화면 이름…]
let arguments = Array(CommandLine.arguments.dropFirst())
guard let folder = arguments.first else {
    print("사용: gadak-snapshot <폴더> [light|dark|both] [\(SampleModel.Shot.allCases.map(\.rawValue).joined(separator: "|"))…]")
    exit(2)
}
let mode = arguments.count > 1 ? arguments[1] : "both"
let names = arguments.dropFirst(2)
/// 창 크기. 좁은 창을 확인할 때 GADAK_SHOT_SIZE=1000x640처럼 준다.
let windowSize = (ProcessInfo.processInfo.environment["GADAK_SHOT_SIZE"] ?? "1320x840").split(separator: "x").compactMap { Double($0) }
precondition(windowSize.count == 2, "GADAK_SHOT_SIZE는 1000x640 꼴이어야 합니다")
let shots = names.isEmpty ? SampleModel.Shot.allCases : names.compactMap(SampleModel.Shot.init)
guard shots.count == (names.isEmpty ? SampleModel.Shot.allCases.count : names.count) else {
    print("모르는 화면 이름이 있습니다: \(names.joined(separator: " "))")
    exit(2)
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

for isDark in mode == "both" ? [false, true] : [mode == "dark"] {
    let appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)!
    app.appearance = appearance
    for shot in shots {
        let sample = try SampleData.model(isFresh: shot == .empty || shot == .welcome)
        let host = NSHostingView(rootView: sample.view(shot))
        let size = SampleModel.isPanel(shot) ? host.fittingSize : NSSize(width: windowSize[0], height: windowSize[1])
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = host
        window.orderBack(nil)
        // 배치, 스크롤 위치 잡기, 등장 효과가 끝날 때까지 돌린다.
        for _ in 0..<12 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now.addingTimeInterval(0.05))
        }
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { fatalError("그림을 만들 수 없습니다") }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let url = URL(fileURLWithPath: folder).appending(path: "\(shot.rawValue)-\(isDark ? "dark" : "light").png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        window.close()
        print(url.lastPathComponent)
    }
}
