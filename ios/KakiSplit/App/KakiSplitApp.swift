import SwiftUI

@main
struct KakiSplitApp: App {
    @State private var model = AppModel.live()

    init() { LocalNotifications.shared.configure() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { url in
                    if GoogleAuth.handle(url) { return }
                    model.open(url)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { model.open(url) }
                }
                .task { await model.start() }
        }
    }
}
