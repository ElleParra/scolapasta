import SwiftUI

@main
struct ScolapastaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            RootView()
                .environmentObject(model)
        } label: {
            Image(systemName: model.menuIcon)
        }
        .menuBarExtraStyle(.window)
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            switch model.screen {
            case .home:
                HomeView()
            case .newShoot(let url):
                if let card = model.cards.first(where: { $0.id == url }) {
                    NewShootView(card: card)
                } else {
                    HomeView()
                }
            case .settings:
                SettingsView()
            }
        }
        .frame(width: 380)
    }
}
