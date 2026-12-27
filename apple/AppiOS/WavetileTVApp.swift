import Features
import SwiftUI
import UIKit

@main
struct WavetileTVApp: App {
    @State private var app = AppModel.launch(deviceName: UIDevice.current.name)

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
        }
    }
}
