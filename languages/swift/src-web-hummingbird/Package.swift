// swift-tools-version:5.10
// Third-party variant "web-hummingbird": Hummingbird 2 (SwiftNIO). The exact version below and the
// committed Package.resolved pin the whole dependency tree; build with --force-resolved-versions.
// swift-log, swift-service-lifecycle and swift-http-types are Hummingbird's own dependencies,
// named here because the programs import them (Logger, ServiceGroup, HTTPFields).
import PackageDescription

let deps: [Target.Dependency] = [
    .product(name: "Hummingbird", package: "hummingbird"),
    .product(name: "Logging", package: "swift-log"),
    .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
    .product(name: "HTTPTypes", package: "swift-http-types"),
]

let package = Package(
    name: "bench-web-hummingbird",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", exact: "2.29.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.14.0"),
        .package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.0.0"),
        .package(url: "https://github.com/apple/swift-http-types.git", from: "1.8.0"),
    ],
    targets: [
        .executableTarget(name: "http", dependencies: deps, path: ".", exclude: ["Package.resolved", "biz-web.swift", "orders-api.swift"], sources: ["http.swift"]),
        .executableTarget(name: "biz-web", dependencies: deps, path: ".", exclude: ["Package.resolved", "http.swift", "orders-api.swift"], sources: ["biz-web.swift"]),
        .executableTarget(name: "orders-api", dependencies: deps, path: ".", exclude: ["Package.resolved", "http.swift", "biz-web.swift"], sources: ["orders-api.swift"]),
    ]
)
