// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Quay",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .executableTarget(
            name: "Quay",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Quay"
        ),
        // WidgetKit extension binary; make-app.sh wraps it into
        // Quay.app/Contents/PlugIns/QuayWidget.appex.
        .executableTarget(
            name: "QuayWidget",
            path: "Sources/QuayWidget"
        ),
    ]
)
