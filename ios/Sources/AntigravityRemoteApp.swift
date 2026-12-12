import SwiftUI

@main
struct AntigravityRemoteApp: App {
    @StateObject private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .onOpenURL { url in
                    handlePairingDeepLink(url)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.wakeOnForeground()
                    }
                }
                .task {
                    store.bonjour.start()
                    store.startConnectionWatchdog()
                    if !store.token.isEmpty {
                        await store.wakeAndHeartbeat()
                    }
                }
        }
    }

    /// Handles one-tap pairing links: agyremote://connect?url=...&token=...
    private func handlePairingDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "agyremote",
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        if let rawURL = comps.queryItems?.first(where: { $0.name == "url" })?.value, !rawURL.isEmpty {
            store.baseURL = rawURL
        }
        if let tok = comps.queryItems?.first(where: { $0.name == "token" })?.value, !tok.isEmpty {
            store.token = tok
        }
        Task { await store.refreshAll() }
    }
}
