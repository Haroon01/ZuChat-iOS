// swift-tools-version: 6.0
import PackageDescription

// Everything without a screen: messages, providers, storage and import. Builds and tests on Linux too.
var dependencies: [Target.Dependency] = []
var targets: [Target] = []

#if os(Linux)
targets.append(.systemLibrary(name: "CSQLite", path: "Sources/CSQLite", providers: [.apt(["libsqlite3-dev"])]))
targets.append(.systemLibrary(name: "CZlib", path: "Sources/CZlib", providers: [.apt(["zlib1g-dev"])]))
dependencies += ["CSQLite", "CZlib"]
#endif

targets += [
    .target(name: "ZuChatCore", dependencies: dependencies, resources: [.process("Resources")]),
    .testTarget(name: "ZuChatCoreTests", dependencies: ["ZuChatCore"]),
]

let package = Package(
    name: "Core",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [.library(name: "ZuChatCore", targets: ["ZuChatCore"])],
    targets: targets
)
