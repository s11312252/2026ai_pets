import SwiftUI

/// 訊息列表：AI 助理置頂，其次是已解鎖聯絡的回報者 / 好友
struct ChatListView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let threads = store.threads.sorted { lhs, rhs in
            if lhs.kind != rhs.kind { return lhs.kind == .assistant }
            return (lhs.lastMessage?.date ?? .distantPast) > (rhs.lastMessage?.date ?? .distantPast)
        }
        List(threads) { thread in
            NavigationLink(value: Route.chat(thread.id)) {
                HStack(spacing: 12) {
                    ChatAvatar(kind: thread.kind, size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(thread.title).font(.headline)
                            Spacer()
                            if let date = thread.lastMessage?.date {
                                Text(date.relativeText).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        HStack {
                            Text(thread.lastMessage?.text ?? thread.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            Spacer()
                            if thread.unreadCount > 0 {
                                Text("\(thread.unreadCount)")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Theme.lostRed))
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .listStyle(.plain)
        .navigationTitle("訊息")
    }
}

struct ChatAvatar: View {
    var kind: ThreadKind
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            Circle().fill(kind == .assistant ? Theme.orange : Color(.systemGray4))
            if kind == .assistant {
                Text("AI").font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(.white)
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.45)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

struct ChatRoomView: View {
    var threadID: UUID

    @Environment(AppStore.self) private var store
    @State private var draft = ""
    @State private var showCall = false

    var body: some View {
        if let thread = store.thread(threadID) {
            room(thread)
        } else {
            ContentUnavailableView("找不到對話", systemImage: "bubble.left")
        }
    }

    private func room(_ thread: ChatThread) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    if let contact = thread.peerContact {
                        Label("聯絡方式：\(contact)", systemImage: "lock.open.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                    ForEach(thread.messages) { message in
                        MessageRow(message: message, threadID: thread.id, kind: thread.kind)
                            .id(message.id)
                    }
                }
                .padding()
            }
            .defaultScrollAnchor(.bottom)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    TextField(thread.kind == .assistant ? "問問 AI 助理，例如「搜救指南」" : "輸入訊息", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(10)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                    Button {
                        store.send(draft, to: thread.id)
                        draft = ""
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 32))
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .onAppear {
                store.markRead(thread.id)
                if let last = thread.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
            .onChange(of: thread.messages.count) { _, _ in
                store.markRead(thread.id)
                if let last = thread.messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .navigationTitle(thread.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if thread.kind == .person {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showCall = true } label: { Image(systemName: "phone.bubble.fill") }
                        .accessibilityLabel("匿名通話")
                }
            }
        }
        .alert("匿名通話", isPresented: $showCall) {
            Button("好") {}
        } message: {
            Text("正式版會透過平台中繼號碼撥打，雙方都看不到彼此的真實電話號碼。")
        }
    }
}

private struct MessageRow: View {
    var message: ChatMessage
    var threadID: UUID
    var kind: ThreadKind

    var body: some View {
        switch message.sender {
        case .system:
            Text(message.text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color(.tertiarySystemFill)))
                .frame(maxWidth: .infinity)
        case .me:
            HStack {
                Spacer(minLength: 60)
                Text(message.text)
                    .padding(12)
                    .foregroundStyle(.white)
                    .background(Theme.orange, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        case .ai, .other:
            HStack(alignment: .top, spacing: 8) {
                ChatAvatar(kind: message.sender == .ai ? .assistant : .person)
                VStack(alignment: .leading, spacing: 6) {
                    if let match = message.match {
                        MatchCardView(card: match, messageID: message.id, threadID: threadID, reasons: message.text)
                    } else {
                        Text(message.text)
                            .padding(12)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    Text(message.date.relativeText).font(.caption2).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 40)
            }
        }
    }
}

/// AI 推播的配對卡片：路人照片、目擊時間地點、相似度、【是，這是我的寵物】/【否，不是】
private struct MatchCardView: View {
    var card: MatchCard
    var messageID: UUID
    var threadID: UUID
    var reasons: String

    @Environment(AppStore.self) private var store

    var body: some View {
        if let sighting = store.sighting(card.sightingID), let post = store.post(card.lostPostID) {
            VStack(alignment: .leading, spacing: 10) {
                NavigationLink(value: Route.sighting(sighting.id)) {
                    PetPhotoView(photoID: sighting.photoID, species: sighting.traits.species, colors: sighting.traits.colors, cornerRadius: 10)
                        .frame(height: 170)
                        .frame(maxWidth: .infinity)
                        .clipped()
                }
                HStack {
                    Text("疑似「\(post.petName)」").font(.headline)
                    Spacer()
                    Text("\(Int(card.score * 100))%")
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(card.score >= 0.85 ? Theme.green : Theme.orange)
                }
                Label(sighting.seenAt.fullText, systemImage: "clock").font(.caption)
                Label(sighting.address, systemImage: "mappin").font(.caption)
                if !reasons.isEmpty {
                    Text(reasons).font(.caption).foregroundStyle(.secondary)
                }
                switch card.decision {
                case .pending:
                    HStack {
                        Button {
                            store.decide(messageID: messageID, threadID: threadID, decision: .confirmed)
                        } label: {
                            Text("是，這是我的寵物").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.green)
                        Button {
                            store.decide(messageID: messageID, threadID: threadID, decision: .rejected)
                        } label: {
                            Text("否，不是").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                case .confirmed:
                    Label("已確認，聯絡方式已解鎖", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.bold()).foregroundStyle(Theme.green)
                case .rejected:
                    Label("已排除", systemImage: "xmark.circle").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: 300)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.orange.opacity(0.4)))
        } else {
            Text("這筆配對資料已不存在").font(.caption).foregroundStyle(.secondary)
        }
    }
}
