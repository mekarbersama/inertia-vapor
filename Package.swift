// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "inertia-vapor",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "Inertia", targets: ["Inertia"]),
    ],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.110.0"),
    ],
    targets: [
        .target(name: "Inertia", dependencies: [.product(name: "Vapor", package: "vapor")]),
        .testTarget(name: "InertiaTests", dependencies: [
            "Inertia",
            .product(name: "VaporTesting", package: "vapor"),
        ]),
    ]
)
