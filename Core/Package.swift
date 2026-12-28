// swift-tools-version: 6.0
import PackageDescription

// Everything without a screen: messages, providers, storage and import. Builds and tests on Linux too.
var dependencies: [Target.Dependency] = [
    .product(name: "cmark-gfm", package: "swift-cmark"),
    .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
]
var targets: [Target] = []

#if os(Linux)
targets.append(.systemLibrary(name: "CSQLite", path: "Sources/CSQLite", providers: [.apt(["libsqlite3-dev"])]))
targets.append(.systemLibrary(name: "CZlib", path: "Sources/CZlib", providers: [.apt(["zlib1g-dev"])]))
dependencies += ["CSQLite", "CZlib"]
#endif

targets += [
    .target(name: "ZuChatCore", dependencies: dependencies, resources: [.process("Resources")]),
    .testTarget(name: "ZuChatCoreTests", dependencies: ["ZuChatCore"], resources: [.copy("Fixtures")]),
]

let package = Package(
    name: "Core",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "ZuChatCore", targets: ["ZuChatCore"])],
    // Apple's Markdown parser
    dependencies: [.package(url: "https://github.com/swiftlang/swift-cmark.git", exact: "0.9.0")],
    targets: targets
)
