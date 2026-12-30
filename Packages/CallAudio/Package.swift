// swift-tools-version: 6.0
import PackageDescription
import Foundation

// Pin the universal WebRTC build by content, without requiring a Git checkout.
let package = Package(
    name: "CallAudio",
    products: [.library(name: "CallAudio", targets: ["WebRTC"])],
    targets: [
        FileManager.default.fileExists(atPath: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("WebRTC.xcframework").path)
        ? .binaryTarget(name: "WebRTC", path: "WebRTC.xcframework")
        : .binaryTarget(
            name: "WebRTC",
            url: "https://github.com/stasel/WebRTC/releases/download/159.0.0/WebRTC-M159.xcframework.zip",
            checksum: "34c3be7fbb40818e1f56215d58998811771692c8324d4583a1237ecc6fbaffa7"
        )
    ]
)
