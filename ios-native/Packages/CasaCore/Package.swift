// swift-tools-version:6.0
// CasaCore – toàn bộ logic nghiệp vụ của CASA Manager, không phụ thuộc UIKit/SwiftUI.
// Build và test được cả trên macOS/iOS lẫn Linux: `swift test`.
import PackageDescription

let package = Package(
    name: "CasaCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "CasaCore", targets: ["CasaCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21"),
    ],
    targets: [
        .target(name: "CasaCore", dependencies: ["ZIPFoundation"]),
        .testTarget(
            name: "CasaCoreTests",
            dependencies: ["CasaCore", .product(name: "ZIPFoundation", package: "ZIPFoundation")],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
