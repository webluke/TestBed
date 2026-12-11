// swift-tools-version:5.10
// Third-party variant "net-alamofire": Alamofire for customer A's requests in biz-desktop. The
// exact version and the committed Package.resolved pin it; build with --force-resolved-versions.
import PackageDescription

let package = Package(
    name: "bench-net-alamofire",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/Alamofire/Alamofire.git", exact: "5.12.2"),
    ],
    targets: [
        .executableTarget(name: "biz-desktop", dependencies: [.product(name: "Alamofire", package: "Alamofire")],
                          path: ".", exclude: ["Package.resolved"], sources: ["biz-desktop.swift"]),
    ]
)
