import Foundation

/// Debug launch arguments (screenshots, design review). All off in Release.
enum DebugFlags {
    #if DEBUG
    static let openSettings = ProcessInfo.processInfo.arguments.contains("-openSettings")
    /// `-sampleLibrary` runs signed in to a made-up library, without a server.
    static let sampleLibrary = ProcessInfo.processInfo.arguments.contains("-sampleLibrary")
    /// `-sampleLoad 20` makes the sample library take that many seconds to load (to look at a refresh).
    static let sampleLoadSeconds = max(UserDefaults.standard.double(forKey: "sampleLoad"), 2)
    /// `-tab library` starts on that tab.
    static let initialTabName = UserDefaults.standard.string(forKey: "tab")
    /// `-gridOverlay` draws the layout grid over the app.
    static let gridOverlay = ProcessInfo.processInfo.arguments.contains("-gridOverlay")
    /// `-showSignIn` opens the sign-in screen without signing the real account out. For looking only:
    /// it runs on a stand-in app, so signing in there doesn't open the main UI.
    static let showSignIn = ProcessInfo.processInfo.arguments.contains("-showSignIn")
    #else
    static let openSettings = false
    static let initialTabName: String? = nil
    static let gridOverlay = false
    #endif
}
