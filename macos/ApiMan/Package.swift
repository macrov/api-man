// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "ApiMan",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ApiMan", targets: ["ApiManApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/krzyzanowskim/STTextView", from: "2.3.9")
    ],
    targets: [
        .executableTarget(
            name: "ApiManApp",
            dependencies: [
                .product(name: "STTextView", package: "STTextView")
            ],
            path: "Sources/ApiManApp",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
