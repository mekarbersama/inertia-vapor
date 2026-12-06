// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "inertia-vapor",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "Inertia", targets: ["Inertia"]),
        .library(name: "InertiaTesting", targets: ["InertiaTesting"]),
        .library(name: "InertiaLeaf", targets: ["InertiaLeaf"]),
    ],
    dependencies: [
        .package(url: "https://github.com/vapor/leaf.git", from: "4.4.0"),
        .package(url: "https://github.com/vapor/leaf-kit.git", from: "1.11.0"),
        .package(url: "https://github.com/vapor/vapor.git", from: "4.110.0"),
    ],
    targets: [
        .target(name: "Inertia", dependencies: [.product(name: "Vapor", package: "vapor")]),
        .target(name: "InertiaLeaf", dependencies: [
            "Inertia",
            .product(name: "Leaf", package: "leaf"),
            .product(name: "LeafKit", package: "leaf-kit"),
            .product(name: "Vapor", package: "vapor"),
        ]),
        .target(name: "InertiaTesting", dependencies: [
            "Inertia",
            .product(name: "VaporTesting", package: "vapor"),
        ]),
        .testTarget(name: "InertiaTestingTests", dependencies: [
            "Inertia",
            "InertiaTesting",
            .product(name: "VaporTesting", package: "vapor"),
        ]),
        .testTarget(name: "InertiaLeafTests", dependencies: [
            "Inertia",
            "InertiaLeaf",
            .product(name: "VaporTesting", package: "vapor"),
        ], resources: [.copy("Views")]),
        .testTarget(name: "InertiaTests", dependencies: [
            "Inertia",
            .product(name: "VaporTesting", package: "vapor"),
        ]),
    ]
)
