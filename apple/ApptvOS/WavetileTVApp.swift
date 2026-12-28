import Features
import SwiftUI

@main
struct WavetileTVApp: App {
    @State private var app = AppModel.launch(deviceName: "Apple TV")

    var body: some Scene {
        WindowGroup {
            TVRootView(app: app)
        }
    }
}
