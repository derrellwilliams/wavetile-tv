import SwiftUI
import AVFoundation
import CoreMedia

enum CaptionSettings {
    static let sizeKey = "caption.scale"
    static let backgroundKey = "caption.background"
    static let offsetKey = "caption.offset"
    static var scale: Double {
        let value = UserDefaults.standard.double(forKey: sizeKey)
        return (0.75...1.5).contains(value) ? value : 1
    }
    static var offset: Double {
        let value = UserDefaults.standard.double(forKey: offsetKey)
        return (-10...10).contains(value) ? value : 0
    }
    static func offset(for id: String) -> Double {
        let value = UserDefaults.standard.object(forKey: offsetKey + "." + id) as? Double
        guard let value, (-10...10).contains(value) else { return offset }
        return value
    }

    static var background: Bool { UserDefaults.standard.bool(forKey: backgroundKey) }

    static func apply(to item: AVPlayerItem) {
        var style: [String: Any] = [kCMTextMarkupAttribute_RelativeFontSize as String: scale * 100]
        if background { style[kCMTextMarkupAttribute_BackgroundColorARGB as String] = [0.8, 0, 0, 0] }
        if let rule = AVTextStyleRule(textMarkupAttributes: style) { item.textStyleRules = [rule] }
    }
}

struct CaptionPreferences: View {
    @AppStorage(CaptionSettings.sizeKey) private var size = 1.0
    @AppStorage(CaptionSettings.offsetKey) private var offset = 0.0
    @AppStorage(CaptionSettings.backgroundKey) private var background = false

    var body: some View {
        Section {
            Picker("Text Size", selection: $size) {
                Text("Small").tag(0.8)
                Text("Standard").tag(1.0)
                Text("Large").tag(1.25)
                Text("Extra Large").tag(1.5)
            }
            Toggle("Dark Background", isOn: $background)
            Picker("Subtitle Timing", selection: $offset) {
                ForEach(-40...40, id: \.self) { step in
                    Text(step == 0 ? "In Sync" : String(format: "%.2f s %@", abs(Double(step)) / 4, step < 0 ? "earlier" : "later"))
                        .tag(Double(step) / 4)
                }
            }
            if size != 1 || background || offset != 0 {
                Button("Reset Subtitles") { size = 1; background = false; offset = 0 }
            }
        } header: {
            Text("Subtitles")
        } footer: {
            Text("Applies when playback starts. Picture subtitles are part of the video. Stream timing adjustments apply on this screen only.")
        }
    }
}
