// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import PackageDescription

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let tinyASRLib = "\(packageRoot)/build/tinyasr/lib"

let package = Package(
    name: "TinyFlow",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TinyFlowCore", targets: ["TinyFlowCore"]),
        .library(name: "TinyFlowASR", targets: ["TinyFlowASR"]),
        .executable(name: "tinyflow-cli", targets: ["tinyflow-cli"]),
        .executable(name: "TinyFlowMac", targets: ["TinyFlowMac"]),
    ],
    targets: [
        .target(
            name: "CTinyASR",
            publicHeadersPath: "include",
            linkerSettings: [
                .unsafeFlags(["-L\(tinyASRLib)", "-ltinyasr"]),
                .linkedLibrary("iconv"),
            ]),
        .target(
            name: "TinyFlowCore",
            linkerSettings: [.linkedLibrary("z")]),
        .target(
            name: "TinyFlowASR",
            dependencies: ["CTinyASR", "TinyFlowCore"]),
        .executableTarget(
            name: "TinyFlowMac",
            dependencies: ["TinyFlowCore", "TinyFlowASR"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
            ]),
        .executableTarget(
            name: "tinyflow-cli",
            dependencies: ["TinyFlowCore", "TinyFlowASR"]),
        .testTarget(
            name: "TinyFlowCoreTests",
            dependencies: ["TinyFlowCore"]),
    ]
)
