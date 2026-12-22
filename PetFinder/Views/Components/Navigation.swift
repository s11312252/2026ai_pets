import SwiftUI

/// 每個分頁共用的路由目的地
struct RouteDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: Route.self) { route in
            destination(for: route)
                .reservesBottomBarSpace()
        }
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .lostPost(let id): LostPostDetailView(postID: id)
        case .sighting(let id): SightingDetailView(sightingID: id)
        case .community(let id): CommunityDetailView(animalID: id)
        case .pathForPost(let id): PathAnalysisView(source: .post(id))
        case .pathForSightings(let ids): PathAnalysisView(source: .sightings(ids))
        case .chatList: ChatListView()
        case .chat(let id): ChatRoomView(threadID: id)
        case .profile: ProfileView()
        case .tasks: TasksView()
        case .checkIn: CheckInCalendarView()
        case .coins: CoinStoreView()
        case .settings: SettingsView()
        }
    }
}

/// 右上角：訊息（AI 助理）+ 頭貼（個人中心）
struct AppToolbar: ViewModifier {
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink(value: Route.chatList) {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .overlay(alignment: .topTrailing) {
                            if store.totalUnread > 0 {
                                Text("\(min(store.totalUnread, 99))")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                    .background(Capsule().fill(Theme.lostRed))
                                    .offset(x: 10, y: -8)
                            }
                        }
                }
                .accessibilityLabel("訊息，\(store.totalUnread) 則未讀")
                NavigationLink(value: Route.profile) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.title3)
                }
                .accessibilityLabel("個人中心")
            }
        }
    }
}

/// 在畫面底部預留自訂導覽列的空間。
/// 注意：套在 NavigationStack 外層不會傳進內部頁面，所以要套在每個分頁根畫面與每個推入的頁面上。
struct BottomBarSpace: ViewModifier {
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: router.isKeyboardVisible ? 0 : BottomBar.reservedHeight)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    func routeDestinations() -> some View { modifier(RouteDestinations()) }
    func appToolbar() -> some View { modifier(AppToolbar()) }
    func reservesBottomBarSpace() -> some View { modifier(BottomBarSpace()) }
}
