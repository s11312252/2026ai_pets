import SwiftUI

/// 任務頁（貓幣）
struct TasksView: View {
    @Environment(AppStore.self) private var store
    @State private var showTip = false

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: "cat.circle.fill").font(.largeTitle).foregroundStyle(Theme.orange)
                    VStack(alignment: .leading) {
                        Text("貓幣").font(.caption).foregroundStyle(.secondary)
                        Text("\(store.profile.coins) Coin").font(.title2.bold())
                            .contentTransition(.numericText())
                    }
                    Spacer()
                    NavigationLink("兌換", value: Route.coins)
                        .buttonStyle(.bordered)
                }
            }
            Section {
                ForEach(DailyTask.allCases) { task in
                    TaskRow(task: task) {
                        if task == .readTip { showTip = true }
                    }
                }
            } header: {
                Text("每日任務")
            } footer: {
                Text("為避免為了刷代幣而濫拍，每日任務只給少量 Coin；真正的大獎勵來自「有效目擊回報」——經 AI 或飼主確認為真，可獲得 \(Rewards.confirmedSightingCoins) Coin 與 \(Rewards.confirmedSightingExp) 經驗值。")
            }
        }
        .navigationTitle("任務")
        .sheet(isPresented: $showTip) { KnowledgeTipView() }
        .animation(.default, value: store.profile.coins)
    }
}

/// 每日打卡月曆
struct CheckInCalendarView: View {
    @Environment(AppStore.self) private var store
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)!.start

    private let calendar = Calendar.current
    private let weekdays = ["日", "一", "二", "三", "四", "五", "六"]

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
                    Spacer()
                    Text(month.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: "zh_Hant_TW"))))
                        .font(.title3.bold())
                    Spacer()
                    Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
                }
                .padding(.horizontal)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 10) {
                    ForEach(weekdays, id: \.self) { day in
                        Text(day).font(.caption.bold()).foregroundStyle(.secondary)
                    }
                    ForEach(Array(days.enumerated()), id: \.offset) { _, date in
                        if let date {
                            dayCell(date)
                        } else {
                            Color.clear.frame(height: 40)
                        }
                    }
                }

                VStack(spacing: 6) {
                    Text("已連續簽到 \(store.checkInStreak) 天").font(.headline)
                    Text("本月共簽到 \(checkedCount) 天").font(.subheadline).foregroundStyle(.secondary)
                }

                Button {
                    store.checkIn()
                } label: {
                    Label(store.checkedInToday ? "今天已經簽到囉" : "今日簽到", systemImage: "pawprint.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(store.checkedInToday)
            }
            .padding()
            .padding(.bottom, 16)
        }
        .navigationTitle("每日打卡")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: store.checkedInToday)
    }

    private var days: [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let leading = calendar.component(.weekday, from: month) - 1
        return Array(repeating: nil, count: leading) + range.map { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    private var checkedCount: Int {
        days.compactMap { $0 }.filter { store.profile.checkIns.contains($0.dayKey) }.count
    }

    private func dayCell(_ date: Date) -> some View {
        let checked = store.profile.checkIns.contains(date.dayKey)
        let isToday = calendar.isDateInToday(date)
        return ZStack {
            if checked {
                Circle().fill(Theme.orange.opacity(0.18))
                Image(systemName: "pawprint.fill").foregroundStyle(Theme.orange).font(.caption)
                    .offset(y: 9)
            }
            Text("\(calendar.component(.day, from: date))")
                .font(.subheadline.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Theme.orange : .primary)
                .offset(y: checked ? -5 : 0)
        }
        .frame(height: 40)
        .overlay {
            if isToday { Circle().stroke(Theme.orange, lineWidth: 1.5) }
        }
    }

    private func shiftMonth(_ value: Int) {
        if let next = calendar.date(byAdding: .month, value: value, to: month) { month = next }
    }
}

/// Coin 兌換：不能換現金，只能換置頂券、加碼懸賞、合作店家折價券
struct CoinStoreView: View {
    @Environment(AppStore.self) private var store
    @State private var pendingItem: RedeemItem?

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: "dollarsign.circle.fill").font(.largeTitle).foregroundStyle(Theme.orange)
                    Text("\(store.profile.coins) Coin").font(.title.bold()).contentTransition(.numericText())
                }
            } footer: {
                Text("Coin 不能兌換現金，避免路人為了點數濫拍。")
            }

            Section("兌換") {
                ForEach(RedeemItem.allCases) { item in
                    HStack(spacing: 12) {
                        Image(systemName: item.symbol).font(.title2).foregroundStyle(Theme.orange).frame(width: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.subheadline.bold())
                            Text(item.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("\(item.cost)") {
                            if item.needsPost {
                                pendingItem = item
                            } else {
                                _ = store.redeem(item)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(store.profile.coins < item.cost || (item.needsPost && activeMyPosts.isEmpty))
                    }
                }
            }

            if !store.profile.coupons.isEmpty {
                Section("我的票券") {
                    ForEach(store.profile.coupons, id: \.self) { coupon in
                        Label(coupon, systemImage: "ticket.fill")
                    }
                }
            }
        }
        .navigationTitle("Coin")
        .animation(.default, value: store.profile.coins)
        .confirmationDialog("要用在哪一則協尋文？", isPresented: Binding(get: { pendingItem != nil }, set: { if !$0 { pendingItem = nil } }), titleVisibility: .visible) {
            ForEach(activeMyPosts) { post in
                Button(post.petName) {
                    if let item = pendingItem { _ = store.redeem(item, postID: post.id) }
                    pendingItem = nil
                }
            }
        }
    }

    private var activeMyPosts: [LostPost] { store.myPosts.filter { !$0.isFound } }
}

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(CloudService.self) private var cloud
    @State private var showGuide = false
    @State private var showReset = false
    @State private var showSignOut = false
    @State private var showSeed = false
    @State private var isSeeding = false

    var body: some View {
        List {
            Section {
                NavigationLink("關於") { InfoTextView(title: "關於", text: AppInfo.about) }
                NavigationLink("使用說明") { InfoTextView(title: "使用說明", text: AppInfo.howTo) }
                NavigationLink("使用條款") { InfoTextView(title: "使用條款", text: AppInfo.terms) }
                NavigationLink("隱私") { InfoTextView(title: "隱私權政策", text: AppInfo.privacy) }
                Button("黃金 24 小時搜救指南") { showGuide = true }
            }

            Section {
                if cloud.isActive {
                    Label("已連線 Firebase", systemImage: "checkmark.icloud.fill").foregroundStyle(Theme.green)
                    LabeledContent("帳號", value: cloud.email ?? "—")
                    Button {
                        showSeed = true
                    } label: {
                        if isSeeding { ProgressView() } else { Text("上傳示範資料到 Firebase") }
                    }
                    .disabled(isSeeding)
                } else {
                    Label("本機示範模式", systemImage: "iphone").foregroundStyle(.secondary)
                }
            } header: {
                Text("雲端")
            } footer: {
                if !cloud.isActive {
                    Text("專案裡還沒有 GoogleService-Info.plist，所以資料只存在這支手機。放入設定檔後會改用 Firebase 帳號登入並同步。")
                }
            }

            Section {
                if cloud.isActive {
                    Button("登出", role: .destructive) { showSignOut = true }
                } else {
                    Button("重置示範資料", role: .destructive) { showReset = true }
                }
            } footer: {
                if !cloud.isActive {
                    Text("會清除本機所有照片、協尋文與聊天紀錄，恢復成第一次開啟的狀態。")
                }
            }
        }
        .navigationTitle("設定")
        .fullScreenCover(isPresented: $showGuide) { GoldenGuideView() }
        .confirmationDialog("確定要重置嗎？", isPresented: $showReset, titleVisibility: .visible) {
            Button("重置", role: .destructive) { store.resetDemoData() }
        }
        .confirmationDialog("確定要登出嗎？", isPresented: $showSignOut, titleVisibility: .visible) {
            Button("登出", role: .destructive) { cloud.signOut() }
        }
        .confirmationDialog("把 App 內建的示範資料（咪咪、阿寶…）上傳到 Firebase？所有使用者都會看到。", isPresented: $showSeed, titleVisibility: .visible) {
            Button("上傳") { Task { await seed() } }
        }
    }

    private func seed() async {
        isSeeding = true
        defer { isSeeding = false }
        do {
            let count = try await cloud.uploadSampleData()
            store.showToast("已上傳 \(count) 筆示範資料", symbol: "icloud.and.arrow.up.fill")
        } catch {
            store.showToast("上傳失敗：\(error.localizedDescription)", symbol: "exclamationmark.icloud")
        }
    }
}

private struct InfoTextView: View {
    var title: String
    var text: String

    var body: some View {
        ScrollView {
            Text(text).padding().frame(maxWidth: .infinity, alignment: .leading).lineSpacing(5)
        }
        .navigationTitle(title)
    }
}

enum AppInfo {
    static let about = """
    尋回走失動物 APP — 孩回來嗎？

    AI 驅動的走失動物雙端互助與尋回平台。路人隨手拍、飼主協尋發文，透過 AI 影像特徵比對、定時社群爬蟲與地圖路徑渲染，主動把線索送到飼主手上，提升黃金 72 小時內的尋回率。

    2026 靜宜大學資訊管理學系 畢業專題
    陳芯霈・林彣媞・鄭姿佳・黃婉凌
    指導老師：簡永仁
    """

    static let howTo = """
    1. 遺失區（首頁）：查看近 72 小時的協尋文，右下角「發布協尋」可上傳多角度照片與特徵。發布後會跳出黃金 24 小時搜救指南。
    2. 中間相機：看到疑似走失的動物就拍照。只能用 App 內相機，照片會自動加上時間、GPS、裝置 ID 防偽浮水印。
    3. AI 助理（右上角訊息）：雙端資料進入資料庫後立即比對，相似度 ≥ 75% 會主動通知飼主，飼主按「是，這是我的寵物」才會解鎖回報者聯絡方式。
    4. 地圖：紅框是遺失、黃框是目擊。同一隻動物被多人拍到會聚合成一個錨點；點「路徑分析」可看到依時間與習性推算的可能移動方向。
    5. 路人拍的全部：AI 沒配對到時，飼主可以依縣市自己翻找。
    6. 浪浪領養：待領養與社區散養分開，避免把社區剪耳貓誤認為走失。
    7. 我的：每日登入、任務與 Coin。Coin 不能換現金，可兌換置頂券、加碼懸賞與合作店家折價券。
    """

    static let terms = """
    1. 請只回報您親眼看到的動物，並使用 App 內相機拍攝。偽造、盜用照片或謊報以詐領懸賞，將停權並保留法律追訴權。
    2. 懸賞金由飼主與回報者自行約定與支付，平台不經手金流。
    3. 社區散養動物有固定照顧者，請勿任意帶走。
    4. 發現受傷動物請優先聯絡當地動物保護處或動物醫院。
    """

    static let privacy = """
    • 位置：只在您拍照回報、發布協尋或查看地圖時使用，用於標記目擊地點與計算路徑。
    • 照片：目擊照片會公開於「路人拍的全部」與地圖上，並嵌入時間、GPS 與裝置 ID 浮水印。
    • 聯絡方式：只有在飼主確認您的目擊回報後，才會提供給該飼主。
    • 裝置 ID：使用 Apple 提供的 identifierForVendor，僅用於防弊驗證。
    • 本示範版所有資料都只存在您的手機中。
    """
}
