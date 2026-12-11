// swift-tools-version:5.10
// Third-party variant "web-vapor": Vapor 4 (SwiftNIO). The exact version below and the committed
// Package.resolved pin the whole dependency tree; build with --force-resolved-versions.
import PackageDescription

let vapor: Target.Dependency = .product(name: "Vapor", package: "vapor")

let package = Package(
    name: "bench-web-vapor",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", exact: "4.122.4"),
    ],
    targets: [
        .executableTarget(name: "http", dependencies: [vapor], path: ".", exclude: ["Package.resolved", "biz-web.swift", "orders-api.swift"], sources: ["http.swift"]),
        .executableTarget(name: "biz-web", dependencies: [vapor], path: ".", exclude: ["Package.resolved", "http.swift", "orders-api.swift"], sources: ["biz-web.swift"]),
        .executableTarget(name: "orders-api", dependencies: [vapor], path: ".", exclude: ["Package.resolved", "http.swift", "biz-web.swift"], sources: ["orders-api.swift"]),
    ]
)
