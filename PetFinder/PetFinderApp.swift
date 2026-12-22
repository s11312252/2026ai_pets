import SwiftUI

@main
struct PetFinderApp: App {
    @State private var store: AppStore
    @State private var router = AppRouter()
    @State private var location = LocationManager()
    @State private var cloud = CloudService.shared

    init() {
        let store = AppStore()
        _store = State(initialValue: store)
        NotificationService.shared.configure()
        // 有 GoogleService-Info.plist 才會連上 Firebase，沒有就是本機示範模式
        CloudService.shared.configure(store: store)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
                .environment(location)
                .environment(cloud)
                .tint(Theme.orange)
                .task {
                    location.requestPermission()
                    #if DEBUG
                    // 自動截圖時（-demoNoPrompts YES）不跳出通知權限視窗
                    if UserDefaults.standard.bool(forKey: "demoNoPrompts") { return }
                    #endif
                    await NotificationService.shared.requestAuthorization()
                }
        }
    }
}
