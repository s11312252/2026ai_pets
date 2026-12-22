import Foundation

/// 黃金 24 小時搜救指南（飼主發文後強制彈出）
enum GoldenGuide {
    struct Step: Identifiable {
        let id = UUID()
        var symbol: String
        var title: String
        var detail: String
    }

    static let steps: [Step] = [
        Step(symbol: "magnifyingglass", title: "先在 300 公尺內地毯式搜尋",
             detail: "多數走失貓會躲在家附近 5 棟房子內。仔細檢查車底、樓梯間、水溝、冷氣外機、灌木叢等暗處。"),
        Step(symbol: "shippingbox.fill", title: "放置熟悉氣味的物品",
             detail: "把貓砂盆、睡墊或您穿過的衣物放在門口或走失地點，氣味能引導牠回家。"),
        Step(symbol: "video.fill", title: "調閱監視器、注意死角",
             detail: "盡快詢問附近店家、里長、管委會調閱監視器，影像通常只保存數天。巷弄轉角與停車場常是死角。"),
        Step(symbol: "moon.stars.fill", title: "夜深人靜時呼喚",
             detail: "晚上 10 點後到清晨最安靜，帶手電筒與牠熟悉的零食，用平常的語氣輕聲呼喚，然後安靜等待。"),
        Step(symbol: "figure.walk", title: "看到時不要追",
             detail: "受驚的動物被追趕會跑得更遠。蹲低、側身、不直視，讓牠自己靠近。"),
        Step(symbol: "doc.richtext.fill", title: "張貼協尋海報、通知院所",
             detail: "在走失地點周邊張貼海報，並通知附近動物醫院、收容所與「全國寵物登記管理資訊網」。"),
        Step(symbol: "cpu.fill", title: "確認晶片登記資料",
             detail: "確認晶片登記的聯絡電話正確，被送到醫院或收容所時才找得到您。"),
        Step(symbol: "bell.badge.fill", title: "交給 AI 持續比對",
             detail: "我們會比對所有路人目擊與爬蟲匯整的外部資訊，相似度達 75% 就會立刻通知您。"),
    ]
}

/// 動保小知識（每日任務）
enum AnimalTips {
    static let tips: [(title: String, body: String)] = [
        ("剪耳貓是什麼？", "耳朵尖端被剪成平口的貓，代表已完成 TNR（誘捕、絕育、回置），通常是社區照顧的街貓，並不是走失的家貓，請不要任意帶走。"),
        ("晶片能幫寵物回家", "依《動物保護法》，犬隻須植入晶片並登記。晶片登記讓動物醫院或收容所拾獲時能立即聯絡飼主。"),
        ("撿到走失動物怎麼辦？", "先確認有沒有項圈名牌，再帶到附近動物醫院掃描晶片；也可以用本 App 拍照回報，讓 AI 幫忙比對協尋文。"),
        ("貓咪走失的習性", "家貓走失後多半就近躲藏、白天不出聲，夜深人靜時才會移動，所以夜間搜尋的成功率比較高。"),
        ("狗狗走失的習性", "狗受驚時會沿著馬路一直跑，可能一天就跑好幾公里，所以要盡快擴大通報範圍並通知附近的人。"),
        ("餵食街貓的好習慣", "定時定點餵食、吃完收走碗盤、保持環境整潔，才不會造成鄰居困擾，也讓愛心媽媽更容易掌握貓咪狀況。"),
    ]

    static var today: (title: String, body: String) {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
        return tips[day % tips.count]
    }
}

/// AI 助理的簡易回覆規則（之後可改接 LLM）
@MainActor
enum AssistantReplies {
    static func reply(to text: String, store: AppStore) -> String {
        if text.contains("指南") || text.contains("怎麼找") || text.contains("搜救") {
            return "黃金 24 小時搜救重點：\n" + GoldenGuide.steps.prefix(5).enumerated()
                .map { "\($0.offset + 1). \($0.element.title)" }.joined(separator: "\n")
                + "\n完整內容可在「我的 → 設定 → 黃金 24 小時搜救指南」查看。"
        }
        if text.contains("懸賞") || text.contains("Coin") || text.contains("代幣") {
            return "Coin 不能兌換現金，但可以兌換協尋置頂券、合作店家折價券，飼主也能用 Coin 加碼懸賞金。目前您有 \(store.profile.coins) Coin。"
        }
        if text.contains("路徑") || text.contains("地圖") {
            return "在協尋文詳情頁按「路徑分析」，我會把所有目擊點依時間排序，結合物種習性畫出可能的移動方向和建議搜尋範圍。"
        }
        let mine = store.myPosts.filter { !$0.isFound }
        if mine.isEmpty {
            return "我是尋回小幫手 🐾 當您發布協尋文，我會 24 小時比對所有路人目擊照片，相似度達 75% 就立刻通知您。輸入「搜救指南」可以查看黃金 24 小時建議。"
        }
        return "我正在持續監控「\(mine.map(\.petName).joined(separator: "、"))」的目擊回報，有相似度 ≥ 75% 的照片會馬上通知您。您也可以到「路人拍」手動翻閱，或輸入「搜救指南」查看建議。"
    }
}
