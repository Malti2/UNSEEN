import SwiftUI

@main
struct UnseenApp: App {
    @StateObject private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        HomeView()
            .fullScreenCover(item: $app.session) { s in
                PlayView(session: s)
                    .environmentObject(app)
            }
    }
}
