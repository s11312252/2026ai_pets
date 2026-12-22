import Foundation

/// 第一次開啟 App 的示範資料（時間都相對於「現在」，所以首頁的 72 小時區一定有內容）
enum SampleData {
    static let myID = UUID(uuidString: "00000000-0000-0000-0000-00000000AAAA")!

    static func make(now: Date = .now) -> AppStore.Snapshot {
        func hoursAgo(_ h: Double) -> Date { now.addingTimeInterval(-h * 3600) }
        func daysAgo(_ d: Double) -> Date { hoursAgo(d * 24) }

        // MARK: 遺失協尋文
        let mimi = LostPost(
            ownerID: UUID(), ownerName: "林小姐", ownerContact: "0912-000-101",
            petName: "咪咪", gender: .male, ageText: "2歲",
            traits: PetTraits(species: .cat, breed: "米克斯黑貓", colors: [.black], collar: .no),
            featuresText: "全黑短毛、6.5 公斤、黃眼睛、尾巴末端微捲",
            ownerMessage: "咪咪很膽小，看到請不要追，拍照回報位置就好，萬分感謝！",
            lostAt: hoursAgo(30), city: "臺中市", address: "臺中市西區向上路一段",
            coordinate: Coordinate(latitude: 24.1468, longitude: 120.6610), reward: 20000
        )
        let abao = LostPost(
            ownerID: UUID(), ownerName: "陳先生", ownerContact: "0912-000-102",
            petName: "阿寶", gender: .female, ageText: "3歲",
            traits: PetTraits(species: .cat, breed: "布偶貓", colors: [.white, .gray], collar: .yes),
            featuresText: "藍眼睛、長毛、戴粉紅色項圈有鈴鐺",
            ownerMessage: "從陽台跑出去的，非常親人，可能會跟陌生人走。",
            lostAt: hoursAgo(10), city: "臺中市", address: "臺中市北區崇德路二段",
            coordinate: Coordinate(latitude: 24.1634, longitude: 120.6856), reward: 5000
        )
        let doudou = LostPost(
            ownerID: UUID(), ownerName: "王同學", ownerContact: "0912-000-103",
            petName: "豆豆", gender: .female, ageText: "4歲",
            traits: PetTraits(species: .dog, breed: "柴犬", colors: [.orange], collar: .yes),
            featuresText: "赤柴、捲尾、藍色項圈、怕打雷",
            ownerMessage: "昨晚放鞭炮受驚跑走，請幫忙留意逢甲一帶！",
            lostAt: hoursAgo(20), city: "臺中市", address: "臺中市西屯區逢甲路",
            coordinate: Coordinate(latitude: 24.1790, longitude: 120.6460), reward: 3000
        )
        let xiaohuang = LostPost(
            ownerID: UUID(), ownerName: "張媽媽", ownerContact: "0912-000-104",
            petName: "小黃", gender: .male, ageText: "5歲",
            traits: PetTraits(species: .dog, breed: "米克斯", colors: [.orange], collar: .yes),
            featuresText: "中型犬、黃色短毛、紅色項圈、左後腳微跛",
            ownerMessage: "小黃很溫和，叫名字會搖尾巴。",
            lostAt: hoursAgo(50), city: "臺中市", address: "臺中市南屯區黎明路二段",
            coordinate: Coordinate(latitude: 24.1385, longitude: 120.6400), reward: 0
        )
        let qiuqiu = LostPost(
            ownerID: UUID(), ownerName: "李小姐", ownerContact: "0912-000-105",
            petName: "球球", gender: .female, ageText: "1歲",
            traits: PetTraits(species: .other, breed: "垂耳兔", colors: [.white, .brown], collar: .no),
            featuresText: "白底咖啡斑、垂耳、體型小",
            ownerMessage: "放風時從門縫溜出去，兔子很怕熱，拜託大家！",
            lostAt: hoursAgo(40), city: "臺中市", address: "臺中市東區復興路四段",
            coordinate: Coordinate(latitude: 24.1370, longitude: 120.6970), reward: 2000
        )
        let lulu = LostPost(
            ownerID: UUID(), ownerName: "黃先生", ownerContact: "0912-000-106",
            petName: "嚕嚕", gender: .male, ageText: "1歲",
            traits: PetTraits(species: .cat, breed: "虎斑貓", colors: [.tabby], collar: .no, marks: []),
            featuresText: "棕色虎斑、白肚子、右耳有小缺口",
            ownerMessage: "已經找了 5 天，還是沒放棄。",
            lostAt: daysAgo(5), city: "臺中市", address: "臺中市北屯區崇德路三段",
            coordinate: Coordinate(latitude: 24.1820, longitude: 120.6990), reward: 1000
        )

        // MARK: 目擊回報
        func appSighting(_ name: String, _ traits: PetTraits, _ note: String, _ seenAt: Date,
                         _ city: String, _ address: String, _ c: Coordinate,
                         kind: SightingKind = .suspectedLost, linked: UUID? = nil) -> Sighting {
            Sighting(
                reporterID: UUID(), reporterName: name, reporterContact: "0900-000-\(Int.random(in: 100...999))",
                kind: kind, traits: traits, note: note, seenAt: seenAt, city: city, address: address,
                coordinate: c, deviceID: UUID().uuidString,
                verificationCode: Watermark.verificationCode(date: seenAt, coordinate: c, deviceID: name),
                linkedLostPostID: linked
            )
        }
        func crawled(_ source: SightingSource, _ traits: PetTraits, _ note: String, _ seenAt: Date,
                     _ city: String, _ address: String, _ c: Coordinate) -> Sighting {
            var s = appSighting("\(source.rawValue) 網友", traits, note, seenAt, city, address, c)
            s.source = source
            s.reporterContact = "請至 \(source.rawValue) 原文私訊發文者"
            s.deviceID = "crawler"
            return s
        }

        let blackCat = PetTraits(species: .cat, colors: [.black], collar: .no)
        let yellowDog = PetTraits(species: .dog, breed: "米克斯", colors: [.orange], collar: .yes)

        let sightings: [Sighting] = [
            // 咪咪：三筆已由飼主確認的目擊，往東北移動 → 路徑分析示範
            appSighting("路人小陳", blackCat, "黑貓躲在機車底下，眼睛黃色，很怕人", mimi.lostAt.addingTimeInterval(3 * 3600),
                        "臺中市", "臺中市西區向上路一段 79 巷", Coordinate(latitude: 24.1482, longitude: 120.6633), linked: mimi.id),
            appSighting("晨跑的阿德", blackCat, "公園旁草叢有一隻黑貓，尾巴尖尖捲捲的", mimi.lostAt.addingTimeInterval(9 * 3600),
                        "臺中市", "臺中市西區美術園道", Coordinate(latitude: 24.1500, longitude: 120.6659), linked: mimi.id),
            appSighting("超商店員", blackCat, "半夜在店門口徘徊，餵牠吃了一點罐頭", mimi.lostAt.addingTimeInterval(16 * 3600),
                        "臺中市", "臺中市西區五權五街", Coordinate(latitude: 24.1523, longitude: 120.6678), linked: mimi.id),
            // 規格書範例：崇德路小三花
            appSighting("TeeTee 的同學", PetTraits(species: .cat, colors: [.calico], collar: .yes),
                        "小三花貓，在崇德路水溝旁發現，親人給摸，脖子上有橘色鈴鐺，看起來很乾淨像是走失的",
                        hoursAgo(6), "臺中市", "臺中市北區崇德路二段", Coordinate(latitude: 24.1655, longitude: 120.6862)),
            // 同一隻黃狗被拍兩次 → 地圖聚合示範（AI 判定與「小黃」高度相似）
            appSighting("外送員阿翔", yellowDog, "黃色中型犬戴紅項圈，在黎明路口徘徊，走路有點跛", hoursAgo(30),
                        "臺中市", "臺中市南屯區黎明路二段", Coordinate(latitude: 24.1420, longitude: 120.6455)),
            appSighting("騎腳踏車的路人", yellowDog, "大黃狗在公益路上沿著人行道走，有項圈", hoursAgo(24),
                        "臺中市", "臺中市南屯區公益路二段", Coordinate(latitude: 24.1446, longitude: 120.6489)),
            appSighting("熱心阿姨", PetTraits(species: .dog, colors: [.white], collar: .no, marks: [.injured]),
                        "白色小狗前腳受傷，在市場附近，已經通知動保處", hoursAgo(15),
                        "彰化縣", "彰化縣彰化市中正路一段", Coordinate(latitude: 24.0810, longitude: 120.5380), kind: .injured),
            appSighting("屏東在地人", PetTraits(species: .cat, colors: [.orange, .white], collar: .no),
                        "橘白小貓在巷口叫，看起來才幾個月大", hoursAgo(12),
                        "屏東縣", "屏東縣屏東市民生路", Coordinate(latitude: 22.6740, longitude: 120.4930), kind: .stray),
            // 爬蟲匯整的外部資訊
            crawled(.dcard, PetTraits(species: .dog, breed: "柴犬", colors: [.orange], collar: .unknown),
                    "逢甲夜市後面看到一隻柴犬，很怕人一直躲，不知道是不是走失的", hoursAgo(14),
                    "臺中市", "臺中市西屯區文華路", Coordinate(latitude: 24.1772, longitude: 120.6478)),
            crawled(.ptt, PetTraits(species: .dog, colors: [.black, .white], collar: .yes),
                    "[目擊] 大里 7-11 門口黑白狗 有紅色項圈", hoursAgo(20),
                    "臺中市", "臺中市大里區中興路二段", Coordinate(latitude: 24.0990, longitude: 120.6780)),
            crawled(.facebook, PetTraits(species: .other, breed: "鸚鵡", colors: [.other], collar: .no),
                    "有人家裡的鸚鵡飛出來嗎？停在騎樓會講「你好」", hoursAgo(8),
                    "彰化縣", "彰化縣彰化市中山路二段", Coordinate(latitude: 24.0760, longitude: 120.5440)),
            crawled(.government, PetTraits(species: .cat, colors: [.tuxedo], collar: .no, marks: [.earTipped]),
                    "收容所通報：拾獲賓士貓一隻，左耳剪耳，已送至動物之家", hoursAgo(36),
                    "臺中市", "臺中市南屯區中台路", Coordinate(latitude: 24.1330, longitude: 120.6290)),
        ]

        // MARK: 浪浪領養 / 社區散養
        let community: [CommunityAnimal] = [
            CommunityAnimal(
                kind: .adoption, name: "花花",
                traits: PetTraits(species: .cat, breed: "三花貓", colors: [.calico]),
                ageText: "1歲", personality: "活潑親人、愛撒嬌", neutered: true,
                city: "臺中市", district: "沙鹿區", haunt: "靜宜貓咪中途之家",
                coordinate: Coordinate(latitude: 24.2270, longitude: 120.5780),
                publisherName: "靜宜貓咪中途", publisherRole: "中途", publisherContact: "line: pu-cats（示範）",
                createdAt: daysAgo(10)
            ),
            CommunityAnimal(
                kind: .adoption, name: "小黑",
                traits: PetTraits(species: .dog, breed: "米克斯犬", colors: [.black]),
                ageText: "2歲", personality: "穩定親人、會坐下握手", neutered: true,
                city: "臺中市", district: "南屯區", haunt: "臺中市動物之家南屯園區",
                coordinate: Coordinate(latitude: 24.1330, longitude: 120.6290),
                publisherName: "臺中市動物之家", publisherRole: "收容所", publisherContact: "04-0000-0000（示範）",
                createdAt: daysAgo(4)
            ),
            CommunityAnimal(
                kind: .adoption, name: "橘子",
                traits: PetTraits(species: .cat, breed: "橘貓", colors: [.orange]),
                ageText: "6個月", personality: "好奇愛玩、食量很大", neutered: false,
                city: "臺中市", district: "北區", haunt: "個人送養",
                coordinate: Coordinate(latitude: 24.1600, longitude: 120.6820),
                publisherName: "王小明", publisherRole: "個人送養", publisherContact: "0912-000-201",
                createdAt: daysAgo(2)
            ),
            CommunityAnimal(
                kind: .community, name: "圖書館大橘",
                traits: PetTraits(species: .cat, breed: "橘貓", colors: [.orange], marks: [.earTipped]),
                ageText: "約5歲", personality: "很胖、會跟學生討食", neutered: true,
                city: "臺中市", district: "沙鹿區", haunt: "靜宜大學圖書館大橋",
                coordinate: Coordinate(latitude: 24.2265, longitude: 120.5795),
                publisherName: "愛心媽媽 陳阿姨", publisherRole: "愛心媽媽", publisherContact: "0912-000-301",
                createdAt: daysAgo(120),
                updates: [
                    CommunityUpdate(authorName: "愛心媽媽 陳阿姨", text: "剛餵食，現在在圖書館大橋下睡覺 😴", date: hoursAgo(2), fed: true),
                    CommunityUpdate(authorName: "資管系同學", text: "今天中午在靜宜大學主顧樓前曬太陽", date: hoursAgo(26)),
                ]
            ),
            CommunityAnimal(
                kind: .community, name: "路邊三花",
                traits: PetTraits(species: .cat, breed: "三花貓", colors: [.calico], marks: [.earTipped]),
                ageText: "約3歲", personality: "怕生但不兇", neutered: true,
                city: "屏東縣", district: "屏東市", haunt: "民生路 183 巷口內",
                coordinate: Coordinate(latitude: 22.6745, longitude: 120.4925),
                publisherName: "屏東巷口餵食小組", publisherRole: "愛心媽媽", publisherContact: "0912-000-302",
                createdAt: daysAgo(60),
                updates: [
                    CommunityUpdate(authorName: "屏東巷口餵食小組", text: "剛餵食，現蹤：民生路 183 巷口內", date: hoursAgo(5), fed: true),
                ]
            ),
            CommunityAnimal(
                kind: .community, name: "崇德路小黃狗",
                traits: PetTraits(species: .dog, breed: "米克斯", colors: [.orange], collar: .no, marks: [.earTipped]),
                ageText: "約4歲", personality: "溫和、會陪人走一段路", neutered: true,
                city: "臺中市", district: "北區", haunt: "崇德路二段公園",
                coordinate: Coordinate(latitude: 24.1640, longitude: 120.6870),
                publisherName: "小黃", publisherRole: "社區居民", publisherContact: "0912-000-303",
                createdAt: daysAgo(30),
                updates: [
                    CommunityUpdate(authorName: "小黃", text: "有什麼新消息嗎？崇德路小黃狗今天有出現 🐶", date: hoursAgo(4)),
                ]
            ),
        ]

        // MARK: 訊息
        var assistant = ChatThread(kind: .assistant, title: "尋回小幫手 AI", subtitle: "24 小時比對目擊回報")
        assistant.messages = [
            ChatMessage(sender: .ai, text: """
            嗨，TeeTee！我是尋回小幫手 AI 🐾
            • 飼主發布協尋文後，我會比對所有路人目擊與爬蟲匯整的資訊，相似度達 75% 就主動通知您。
            • 路人用中間的相機按鈕隨手拍，我會自動加上時間、GPS 與裝置 ID 防偽浮水印。
            輸入「搜救指南」可以查看黃金 24 小時搜救建議。
            """, date: hoursAgo(48)),
        ]
        assistant.unreadCount = 1

        var volunteer = ChatThread(kind: .person, title: "愛心媽媽 陳阿姨", subtitle: "社區散養", peerContact: "0912-000-301")
        volunteer.messages = [
            ChatMessage(sender: .other, text: "嗨！崇德路那隻小黃狗今天也有出現喔，牠是社區散養的，不是走失的，大家不用擔心 🐶", date: hoursAgo(3)),
        ]
        volunteer.unreadCount = 1

        // MARK: 個人資料
        var profile = UserProfile(
            id: myID, name: "TeeTee", city: "臺中市", age: 23,
            contact: "0900-000-000（示範）", exp: 40, coins: 120
        )
        profile.checkIns = [daysAgo(1).dayKey, daysAgo(2).dayKey, daysAgo(4).dayKey]

        return AppStore.Snapshot(
            lostPosts: [abao, doudou, mimi, qiuqiu, xiaohuang, lulu],
            sightings: sightings,
            community: community,
            threads: [assistant, volunteer],
            profile: profile
        )
    }
}
