import SwiftUI

/// Firebase 信箱登入／註冊（有 GoogleService-Info.plist 時才會出現）
struct LoginView: View {
    @Environment(CloudService.self) private var cloud

    @State private var isSignUp = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var errorText: String?
    @State private var isWorking = false
    @State private var showReset = false
    @State private var resetSent = false

    private var canSubmit: Bool {
        email.contains("@") && password.count >= 6 && (!isSignUp || !name.trimmingCharacters(in: .whitespaces).isEmpty) && !isWorking
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    ZStack {
                        Circle().fill(Theme.orange).frame(width: 96, height: 96)
                        Image(systemName: "pawprint.fill").font(.system(size: 44)).foregroundStyle(.white)
                    }
                    Text("尋回走失動物").font(.largeTitle.bold())
                    Text("孩回來嗎？讓每一隻走失的毛孩被看見、被找到")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 40)

                Picker("", selection: $isSignUp.animation()) {
                    Text("登入").tag(false)
                    Text("註冊").tag(true)
                }
                .pickerStyle(.segmented)

                VStack(spacing: 12) {
                    if isSignUp {
                        field("暱稱", systemImage: "person.fill") {
                            TextField("暱稱", text: $name).textContentType(.nickname)
                        }
                    }
                    field("信箱", systemImage: "envelope.fill") {
                        TextField("信箱", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    field("密碼", systemImage: "lock.fill") {
                        SecureField("密碼（至少 6 個字元）", text: $password)
                            .textContentType(isSignUp ? .newPassword : .password)
                    }
                }

                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.lostRed)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    Task { await submit() }
                } label: {
                    Group {
                        if isWorking { ProgressView().tint(.white) } else { Text(isSignUp ? "註冊並開始使用" : "登入").font(.headline) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canSubmit)

                if !isSignUp {
                    Button("忘記密碼？") { showReset = true }
                        .font(.subheadline)
                }

                Text("登入後，您的協尋文與目擊回報會即時同步給所有使用者，AI 比對到相似的寵物時也會通知您。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .alert("重設密碼", isPresented: $showReset) {
            TextField("信箱", text: $email)
                .textInputAutocapitalization(.never)
                .keyboardType(.emailAddress)
            Button("寄出重設信") { Task { await sendReset() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("我們會寄一封重設密碼的信到這個信箱。")
        }
        .alert("已寄出重設信", isPresented: $resetSent) {
            Button("好") {}
        } message: {
            Text("請到 \(email) 收信，依照信中的連結設定新密碼。")
        }
        .interactiveDismissDisabled()
    }

    private func field<Content: View>(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage).foregroundStyle(Theme.orange).frame(width: 22)
            content()
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel(title)
    }

    private func submit() async {
        errorText = nil
        isWorking = true
        defer { isWorking = false }
        do {
            let trimmedEmail = email.trimmingCharacters(in: .whitespaces)
            if isSignUp {
                try await cloud.signUp(name: name.trimmingCharacters(in: .whitespaces), email: trimmedEmail, password: password)
            } else {
                try await cloud.signIn(email: trimmedEmail, password: password)
            }
        } catch {
            errorText = CloudService.message(for: error)
        }
    }

    private func sendReset() async {
        do {
            try await cloud.sendPasswordReset(email: email.trimmingCharacters(in: .whitespaces))
            resetSent = true
        } catch {
            errorText = CloudService.message(for: error)
        }
    }
}
