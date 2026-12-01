// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "CodexQuotaAtoll",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "codex-quota-atoll", targets: ["CodexQuotaAtoll"]),
    ],
    dependencies: [
        .package(
            url: "https://github.com/Ebullioscopic/AtollExtensionKit.git",
            revision: "23d843ef1b715bb0c2b6debca8399ab9cee306d3"
        ),
    ],
    targets: [
        .target(name: "CodexQuotaCore"),
        .executableTarget(
            name: "CodexQuotaAtoll",
            dependencies: [
                "CodexQuotaCore",
                .product(name: "AtollExtensionKit", package: "AtollExtensionKit"),
            ]
        ),
        .testTarget(name: "CodexQuotaCoreTests", dependencies: ["CodexQuotaCore"]),
        .testTarget(name: "CodexDashboardUITests", dependencies: ["CodexQuotaAtoll", "CodexQuotaCore"]),
    ]
)
