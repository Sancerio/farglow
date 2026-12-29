import SwiftUI

@main
struct PinchDeskApp: App {
    init() {
        if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
            for key in [
                "savedComputers", "lastHost", "lastPort", "rememberPassword",
                "authenticationMode", "lastMacUsername", "pointerMode", "hasSeenLaptopGuide",
                "showsTrackpadPanel", "smoothScrolling", "scrollSpeed", "reverseScrolling",
                "selectedComputer", "freeTime", "hasLicense", "keyboardStyle"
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
