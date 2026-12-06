// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KitchenSink",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(name: "inertia-vapor", path: "../.."),
        .package(url: "https://github.com/vapor/vapor.git", from: "4.110.0"),
        .package(url: "https://github.com/vapor/fluent.git", from: "4.12.0"),
        .package(url: "https://github.com/vapor/fluent-sqlite-driver.git", from: "4.8.0"),
    ],
    targets: [
        .executableTarget(name: "Demo", dependencies: [
            .product(name: "Inertia", package: "inertia-vapor"),
            .product(name: "Vapor", package: "vapor"),
            .product(name: "Fluent", package: "fluent"),
            .product(name: "FluentSQLiteDriver", package: "fluent-sqlite-driver"),
        ]),
        .testTarget(name: "DemoTests", dependencies: [
            "Demo",
            .product(name: "InertiaTesting", package: "inertia-vapor"),
            .product(name: "VaporTesting", package: "vapor"),
        ]),
    ]
)
