// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ShelbyCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "ShelbyCore", targets: ["ShelbyCore"])
    ],
    targets: [
        .target(name: "ShelbyCore"),
        .testTarget(name: "ShelbyCoreTests", dependencies: ["ShelbyCore"],
                    resources: [.copy("Fixtures")])
    ]
)
