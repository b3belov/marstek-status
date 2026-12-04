// swift-tools-version: 6.0
import Foundation
import PackageDescription

// SwiftPM 6.4's Swift Build backend does not discover the Command Line Tools testing plug-in.
let explicitDevDir = ProcessInfo.processInfo.environment["DEVELOPER_DIR"]
let cltPlugin = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
let useCLTTestingPlugin: Bool = {
    if let explicitDevDir {
        return explicitDevDir == "/Library/Developer/CommandLineTools"
            && FileManager.default.fileExists(atPath: cltPlugin)
    }
    return !FileManager.default.fileExists(atPath: "/Applications/Xcode.app")
        && FileManager.default.fileExists(atPath: cltPlugin)
}()
let testingSettings: [SwiftSetting] = useCLTTestingPlugin
    ? [.unsafeFlags(["-load-plugin-library", cltPlugin])]
    : []

let package = Package(
    name: "MarstekStatus",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MarstekStatus", targets: ["MarstekStatus"]),
        .library(name: "MarstekCore", targets: ["MarstekCore"])
    ],
    targets: [
        .target(name: "MarstekCore"),
        .executableTarget(name: "MarstekStatus", dependencies: ["MarstekCore"]),
        .testTarget(name: "MarstekCoreTests", dependencies: ["MarstekCore"], swiftSettings: testingSettings)
    ]
)
