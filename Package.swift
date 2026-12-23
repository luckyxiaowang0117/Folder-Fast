// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QuickFolderBar",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "QuickFolderBar", targets: ["QuickFolderBar"])],
    targets: [
        .target(name: "FolderCore", path: "QuickFolderBar",
                exclude: ["Info.plist", "QuickFolderBar.entitlements", "QuickFolderBarApp.swift", "Views"],
                sources: ["Models", "Services", "ViewModels"]),
        .target(name: "FolderUI", dependencies: ["FolderCore"], path: "QuickFolderBar/Views"),
        .executableTarget(name: "QuickFolderBar", dependencies: ["FolderCore", "FolderUI"], path: "QuickFolderBar",
                          exclude: ["Info.plist", "QuickFolderBar.entitlements", "Models", "Services", "ViewModels", "Views"],
                          sources: ["QuickFolderBarApp.swift"]),
        .executableTarget(name: "FolderChecks", dependencies: ["FolderCore", "FolderUI"], path: "Checks")
    ]
)
