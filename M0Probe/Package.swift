// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "M0ProbeCore",
    products: [.library(name: "M0ProbeCore", targets: ["M0ProbeCore"])],
    targets: [
        .target(name: "M0ProbeCore", path: "Core", exclude: ["Wiktionary.json"], resources: [.copy("English.sqlite"), .copy("CMUdict.sqlite")]),
        .testTarget(name: "M0ProbeCoreTests", dependencies: ["M0ProbeCore"], path: "Tests")
    ]
)