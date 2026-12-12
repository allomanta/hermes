import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override init() {
    super.init()
    #if DEBUG
      let temporaryDirectory = "/private/tmp/hermes-debug/"
      try? FileManager.default.createDirectory(
        atPath: temporaryDirectory,
        withIntermediateDirectories: true
      )
      setenv("TMPDIR", temporaryDirectory, 1)
    #endif
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
