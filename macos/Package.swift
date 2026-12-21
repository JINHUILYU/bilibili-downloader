// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "BiliDownloader",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "BiliDownloader", targets: ["BiliDownloader"])
    ],
    targets: [
        .executableTarget(
            name: "BiliDownloader",
            path: "Sources/BiliDownloaderApp"
        )
    ]
)
