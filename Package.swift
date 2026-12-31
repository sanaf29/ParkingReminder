// swift-tools-version:5.9
// Only for running the logic tests with `swift test`. To build the app, open ParkingReminder.xcodeproj.
import PackageDescription

let package = Package(
    name: "ParkingReminderLogic",
    platforms: [.macOS(.v13), .iOS(.v17)],
    targets: [
        .target(name: "ParkingLogic", path: "ParkingReminder/Logic"),
        .testTarget(name: "LogicTests", dependencies: ["ParkingLogic"], path: "Tests/LogicTests")
    ]
)
