import SwiftUI

@main
struct TailVNCApp: App {
    init() {
        if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
            for key in [
                "savedComputers", "lastHost", "lastPort", "rememberPassword",
                "authenticationMode", "lastMacUsername", "pointerMode", "hasSeenLaptopGuide",
                "showsTrackpadPanel", "smoothScrolling", "scrollSpeed", "reverseScrolling",
                "selectedComputer", "freeTime"
            ] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
