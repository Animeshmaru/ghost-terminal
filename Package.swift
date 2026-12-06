// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GhostTerminal",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "GhostTerminal", targets: ["GhostTerminal"]),
        .executable(name: "ghost-capture-test", targets: ["ghost-capture-test"]),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.10.0"),
    ],
    targets: [
        .executableTarget(
            name: "GhostTerminal",
            dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")]
        ),
        .executableTarget(name: "ghost-capture-test"),
    ]
)
