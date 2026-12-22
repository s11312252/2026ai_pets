import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(CloudService.self) private var cloud

    /// 有接 Firebase 但還沒登入 → 先顯示登入畫面
    private var needsLogin: Bool {
        cloud.isConfigured && cloud.hasResolvedAuth && !cloud.isSignedIn
    }

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.tab) {
            HomeView()
                .tag(AppTab.lost)
                .toolbar(.hidden, for: .tabBar)
            MapSearchView()
                .tag(AppTab.map)
                .toolbar(.hidden, for: .tabBar)
            CommunityView()
                .tag(AppTab.community)
                .toolbar(.hidden, for: .tabBar)
            SightingsWallView()
                .tag(AppTab.sightings)
                .toolbar(.hidden, for: .tabBar)
        }
        .overlay(alignment: .bottom) {
            if !router.isKeyboardVisible {
                BottomBar(selection: $router.tab) {
                    router.showCapture = true
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: router.isKeyboardVisible)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            router.isKeyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            router.isKeyboardVisible = false
        }
        .fullScreenCover(isPresented: $router.showCapture) {
            QuickCaptureView()
        }
        .fullScreenCover(isPresented: .constant(needsLogin)) {
            LoginView()
        }
        #if DEBUG
        .task { await DebugLaunch.apply(store: store, router: router) }
        #endif
        .overlay(alignment: .top) {
            if let toast = store.toast {
                ToastView(toast: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(2.6))
                        withAnimation { store.toast = nil }
                    }
                    .onTapGesture { withAnimation { store.toast = nil } }
            }
        }
        .animation(.spring(duration: 0.35), value: store.toast)
    }
}

/// 底部導覽列：遺失區、地圖、【快速拍照（置中大圓鈕）】、浪浪領養、路人拍的全部
struct BottomBar: View {
    /// 每個分頁底部要預留的高度（不含 Home 指示條）：上邊距 6 + 中間圓鈕 64
    static let reservedHeight: CGFloat = 70

    @Binding var selection: AppTab
    var onCapture: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            item(.lost, title: "遺失區", symbol: "house.fill")
            item(.map, title: "地圖", symbol: "map.fill")
            captureButton
            item(.community, title: "浪浪領養", symbol: "heart.circle.fill")
            item(.sightings, title: "路人拍的", symbol: "photo.stack.fill")
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .background {
            Rectangle()
                .fill(.bar)
                .ignoresSafeArea(edges: .bottom)
                .shadow(color: .black.opacity(0.08), radius: 6, y: -2)
        }
    }

    private func item(_ tab: AppTab, title: String, symbol: String) -> some View {
        Button {
            selection = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 20))
                    .symbolEffect(.bounce, value: selection == tab)
                Text(title)
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(selection == tab ? Theme.orange : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == tab ? .isSelected : [])
    }

    private var captureButton: some View {
        Button(action: onCapture) {
            ZStack {
                Circle()
                    .fill(Theme.orange)
                    .frame(width: 64, height: 64)
                    .shadow(color: Theme.orange.opacity(0.45), radius: 8, y: 4)
                Circle()
                    .stroke(.white, lineWidth: 3)
                    .frame(width: 54, height: 54)
                Image(systemName: "camera.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .offset(y: -14)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("快速拍照回報")
    }
}
