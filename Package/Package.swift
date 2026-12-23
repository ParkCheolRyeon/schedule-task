// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Gadak",
    defaultLocalization: "ko",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "GadakCore", targets: ["GadakCore"]),
        .library(name: "GadakUI", targets: ["GadakUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.1")
    ],
    targets: [
        // 화면을 모르는 순수 로직: 모델, 저장, 파서, 스레드 상태 판단, 알림 계획, 슬랙 동기화
        .target(
            name: "GadakCore",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")]
        ),
        // SwiftUI 화면과 macOS 서비스(캘린더, 알림, 파일)
        .target(
            name: "GadakUI",
            dependencies: ["GadakCore"],
            resources: [.copy("Resources/Fonts")],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        // 창을 띄우지 않고 화면을 PNG로 뽑아 확인하는 개발 도구
        .executableTarget(
            name: "gadak-snapshot",
            dependencies: ["GadakUI", "GadakCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "GadakCoreTests", dependencies: ["GadakCore"]),
        .testTarget(
            name: "GadakUITests",
            dependencies: ["GadakUI", "GadakCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
