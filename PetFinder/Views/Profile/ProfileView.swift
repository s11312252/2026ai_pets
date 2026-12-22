import SwiftUI

/// 個人中心：名稱、地區、等級（動保榮譽值）、修改資料、Coin、每日登入、精簡任務區、我的協尋文
struct ProfileView: View {
    @Environment(AppStore.self) private var store
    @State private var showEdit = false
    @State private var showTip = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                HStack(spacing: 12) {
                    Button { showEdit = true } label: {
                        Label("修改資料", systemImage: "pencil").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    NavigationLink(value: Route.coins) {
                        Label("Coin \(store.profile.coins)", systemImage: "dollarsign.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)

                HStack(spacing: 12) {
                    NavigationLink(value: Route.checkIn) {
                        Label(store.checkedInToday ? "今日已登入" : "每日登入", systemImage: store.checkedInToday ? "checkmark.circle.fill" : "calendar")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    NavigationLink(value: Route.chatList) {
                        Label("訊息", systemImage: "bubble.left.and.bubble.right.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)

                taskSection
                myPostsSection
            }
            .padding()
            .padding(.bottom, 16)
        }
        .background(Theme.background)
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.settings) { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("設定")
            }
        }
        .sheet(isPresented: $showEdit) { EditProfileView() }
        .sheet(isPresented: $showTip) { KnowledgeTipView() }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(store.profile.name).font(.title.bold())
                    TagLabel(text: "Lv.\(store.profile.level)", color: Theme.orange, filled: true)
                }
                Text("\(store.profile.city) · \(store.profile.age)y").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Level \(store.profile.level)").font(.subheadline.bold())
                        Spacer()
                        Text("動保榮譽值 \(store.profile.exp % UserProfile.expPerLevel)/\(UserProfile.expPerLevel)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: store.profile.levelProgress)
                        .tint(Theme.orange)
                }
                .padding(.top, 4)
                if store.profile.confirmedReports > 0 {
                    Label("有效目擊回報 \(store.profile.confirmedReports) 次", systemImage: "rosette")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.green)
                }
            }
            Spacer(minLength: 16)
            ZStack {
                Circle().fill(Theme.orange.opacity(0.15))
                Image(systemName: "cat.fill").font(.system(size: 38)).foregroundStyle(Theme.orange)
            }
            .frame(width: 84, height: 84)
        }
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private var taskSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("任務區").font(.headline)
                Spacer()
                NavigationLink("查看全部", value: Route.tasks).font(.subheadline)
            }
            ForEach(DailyTask.allCases.prefix(4)) { task in
                TaskRow(task: task) {
                    if task == .readTip { showTip = true }
                }
            }
            Text("有效目擊回報（經飼主確認）可獲得 \(Rewards.confirmedSightingCoins) Coin 與 \(Rewards.confirmedSightingExp) 經驗值。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private var myPostsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("我的協尋文").font(.headline)
            if store.myPosts.isEmpty {
                Text("還沒有發布協尋文").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(store.myPosts) { post in
                NavigationLink(value: Route.lostPost(post.id)) {
                    LostPostCard(post: post, isMine: true)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TaskRow: View {
    var task: DailyTask
    var onOpen: () -> Void = {}

    @Environment(AppStore.self) private var store

    var body: some View {
        let progress = store.progress(of: task)
        let complete = store.isComplete(task)
        let claimed = store.isClaimed(task)

        HStack(spacing: 12) {
            Image(systemName: claimed ? "checkmark.circle.fill" : (complete ? "circle.inset.filled" : "circle"))
                .font(.title3)
                .foregroundStyle(claimed ? Theme.green : (complete ? Theme.orange : Color.secondary))
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).font(.subheadline.weight(.semibold))
                Text(task.goal > 1 ? "\(task.detail)（\(progress)/\(task.goal)）" : task.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if claimed {
                Text("已完成").font(.caption.bold()).foregroundStyle(Theme.green)
            } else if complete {
                Button("領取 +\(task.coinReward)") { store.claim(task) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            } else if task == .readTip {
                Button("去閱讀", action: onOpen)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            } else {
                Text("+\(task.coinReward) Coin").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct EditProfileView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var city = ""
    @State private var age = 20
    @State private var contact = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("暱稱", text: $name)
                Picker("地區", selection: $city) {
                    ForEach(Taiwan.cities, id: \.self) { Text($0).tag($0) }
                }
                Stepper("年齡：\(age)", value: $age, in: 10...100)
                Section {
                    TextField("聯絡方式", text: $contact)
                } footer: {
                    Text("只有在飼主確認您的目擊回報後，才會把聯絡方式提供給對方。")
                }
            }
            .navigationTitle("修改資料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        store.updateProfile(name: name, city: city, age: age, contact: contact)
                        dismiss()
                    }
                    .bold()
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                name = store.profile.name
                city = store.profile.city
                age = store.profile.age
                contact = store.profile.contact
            }
        }
    }
}

struct KnowledgeTipView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let tip = AnimalTips.today
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "book.pages.fill").font(.system(size: 44)).foregroundStyle(Theme.orange)
                    Text(tip.title).font(.title.bold())
                    Text(tip.body).font(.body).lineSpacing(6)
                }
                .padding(24)
            }
            .navigationTitle("動保小知識")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Button {
                    store.advanceTask(.readTip)
                    dismiss()
                } label: {
                    Text("我讀完了").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding()
            }
        }
        .presentationDetents([.medium, .large])
    }
}
