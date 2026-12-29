import SwiftUI

@main
struct NightdialTVApp: App {
    @StateObject private var app: AppModel
    @StateObject private var tv: TVModel
    @Environment(\.scenePhase) private var phase

    init() {
        Fonts.registerAll()   // bundled fonts must be ready before the first screen draws
        let a = AppModel()
        _app = StateObject(wrappedValue: a)
        _tv = StateObject(wrappedValue: TVModel(a))
    }

    var body: some Scene {
        WindowGroup {
            TVRootView()
                .environmentObject(app)
                .environmentObject(app.player)
                .environmentObject(app.vod)
                .environmentObject(tv)
                .environmentObject(tv.full)
        }
        .onChange(of: phase) { _, now in tv.phaseChanged(now) }
    }
}
