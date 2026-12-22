# 2026ai_pets：尋回走失動物 APP

| 資料夾／檔案 | 內容 | 用什麼開 |
|---|---|---|
| `index.html` | 網頁版前端 | 瀏覽器、VS Code |
| `PetFinder.xcodeproj`、`PetFinder/` | iOS App（SwiftUI） | **Xcode，只能在 Mac 上執行** |
| `AIModel/` | Python：YOLOv8 + ResNet50 比對照片、辨識率測試、轉換模型 | VS Code（Mac、Windows 都可以） |
| `Firebase/` | Firestore／Storage 安全規則 | Firebase CLI |

**Windows 組員**：iOS App 只能在 Mac 上用 Xcode 編譯執行，Windows 可以看、可以改 Swift 程式碼，但沒辦法跑；Python 的 `AIModel/` 在 Windows 上可以照常跑，設定方式見 [`AIModel/README.md`](AIModel/README.md) 的「Windows」段落。測試照片沒有放上 GitHub（含 GPS 位置和人臉），請跟組員拿，放進 `AIModel/photos/`。

---

## iOS App（SwiftUI）

> 孩回來嗎？——依照《「尋回走失動物 APP」產品規格與介面功能規劃書》、7/9 手繪線框圖、第 5、6 次會議紀錄實作的 iOS App。

- Xcode 專案、SwiftUI、iOS 17 以上，Bundle ID：`com.lostpetfinder.ios`（與 Firebase 註冊的一致）
- 後端：Firebase（Auth 信箱登入、Firestore）。**沒放 `GoogleService-Info.plist` 時自動用本機示範模式**，打開就能跑
- 第一次開啟就有台中地區的示範資料（時間都相對於「現在」，首頁 72 小時區一定有內容）
- AI：**YOLOv8n-seg 去背 + ResNet50 特徵向量**，以 Core ML 在手機上執行（模擬器也能跑）；Python 環境、辨識率測試與模型轉換在 [`AIModel/`](AIModel/README.md)

---

## Firebase 設定

專案已建好並接上 App：

| 項目 | 設定 |
|---|---|
| Firebase 專案 | `lostpetfinder-2026`（顯示名稱 LostPetFinder，[Console](https://console.firebase.google.com/project/lostpetfinder-2026/overview)） |
| iOS App | Bundle ID `com.lostpetfinder.ios`，設定檔已放在 `PetFinder/GoogleService-Info.plist` |
| Firestore | `(default)` 資料庫，位置 **asia-east1（台灣彰化）**，安全規則已部署 |
| Authentication | 電子郵件／密碼 |
| Storage | 尚未啟用（需要 Blaze 方案，見下方） |

**測試帳號**（只用於開發測試，`.test` 信箱收不到信，所以不能用「忘記密碼」）

| 帳號 | 用途 |
|---|---|
| tester1@lostpetfinder.test | 飼主：發布協尋文 |
| tester2@lostpetfinder.test | 路人：回報目擊 |

密碼**不放在 GitHub**（這個 repo 是公開的），請在組員群組裡問。也可以在 App 登入畫面切到「註冊」，自己註冊一個帳號。

**組員要加入專案**：Console → 專案設定 → 使用者和權限 → 新增成員，輸入對方的 Google 帳號。

**修改安全規則後重新部署**：

```bash
cd ~/Desktop/專題/PetFinder/Firebase
```
```bash
firebase deploy --only firestore:rules --project lostpetfinder-2026
```

規則在 `Firebase/firestore.rules`：只有登入者能讀；只有本人能改自己的協尋文／目擊；飼主確認配對時只能改目擊的 `linkedLostPostID`，而且那則協尋文必須是他的；任何人都能替社區散養動物新增一筆動態。

資料庫是空的時候：App 裡「我的 → ⋯ → 設定 → 上傳示範資料到 Firebase」可以把咪咪、阿寶等示範資料放上去。

**想回到本機示範模式**（不連 Firebase）：把 `PetFinder/GoogleService-Info.plist` 移出資料夾再重新執行。

**資料放在哪裡**

| Firestore 集合 | 內容 |
|---|---|
| `users/{uid}` | 使用者資料（暱稱、地區、Coin、經驗值、任務進度） |
| `lostPosts/{id}` | 協尋文 |
| `sightings/{id}` | 目擊回報（含路人隨手拍與爬蟲匯整） |
| `communityAnimals/{id}` | 待領養／社區散養，動態在 `updates` 陣列 |
| `photos/{photoID}` | 照片（縮到 960px 的 JPEG，約 80~200 KB） |

**照片與 Cloud Storage**：新的 Firebase 專案要升級 Blaze（隨用隨付）方案才能用 Storage。經費確定前，照片先縮小存在 Firestore 的 `photos` 集合（在免費額度內）。升級後把 `Services/CloudService.swift` 裡的 `CloudConfig.usesCloudStorage` 改成 `true`，並部署 `Firebase/storage.rules`。

**跨手機通知**：別人上傳新的目擊時，飼主手機上的 App 會即時收到並在本機做 AI 比對，達 75% 就推播配對卡片；路人回報被飼主確認後，路人的手機也會拿到「有效目擊回報」獎勵。App 完全關掉時收不到，要做到這點需要 Cloud Functions + APNs（同樣要 Blaze 方案）。

**聊天、AI 助理訊息**目前只存在各自的手機。

---

## 快速開始

1. **第一次使用 Xcode 要先同意授權**：直接打開 Xcode 依畫面同意（需輸入電腦密碼），或在終端機執行
   ```bash
   sudo xcodebuild -license accept
   ```
2. 雙擊 `PetFinder.xcodeproj` 開啟專案。
3. 上方工具列選一台模擬器（例如 iPhone 17），按 ▶︎（⌘R）。
4. **裝到自己的 iPhone**：點左側專案 → `PetFinder` target → *Signing & Capabilities* → Team 選自己的 Apple ID。如果 Bundle Identifier 衝突，改成 `com.lostpetfinder.ios.你的名字`。

### 模擬器小技巧
- **第一次要下載 iOS 模擬器**（約 8 GB）：Xcode → Settings → Components，或終端機執行 `xcodebuild -downloadPlatform iOS`。
- **拍照**：模擬器的虛擬相機只拍得到灰色畫面，所以模擬器上中間的拍照鈕會改成「從相簿選擇（僅供測試）」。實機一律強制用相機。把照片檔**拖進模擬器視窗**就會加入相簿。
- **定位**：模擬器預設在美國。選單 *Features → Location → Custom Location…* 輸入 `24.1500, 120.6650`（台中西區）。GPS 不在台灣時，App 會自動改用台中當預設位置。
- **AI 在模擬器上也能跑**：YOLOv8n-seg 與 ResNet50 是 Core ML 模型，模擬器用 CPU 執行，分析兩張照片約 1 秒（實機會用 Neural Engine，更快）。

### 自動截圖 / 測試用啟動參數（只在 Debug 建置有效）
在 Xcode 的 *Product → Scheme → Edit Scheme → Run → Arguments* 加入，或用終端機：
```bash
xcrun simctl launch booted com.lostpetfinder.ios -demoNoPrompts YES -demoTab map
```
- `-demoTab lost|map|community|sightings`：直接開某個分頁
- `-demoRoute post|path|assistant|chats|profile|tasks|checkin|coins|sighting|animal|capture`：直接開某個畫面（post / path 是咪咪）
- `-demoReset YES`：重置示範資料；`-demoNoPrompts YES`：不跳通知權限視窗
- `-demoFlow match`（可加 `-demoConfirm YES`）：用 App 資料夾的 `Documents/test_lost.jpg`、`test_sighting.jpg` 自動跑一次「發協尋 → 路人回報 → AI 配對 →（飼主確認）」，結果寫在 `Documents/debug_log.txt`

詳細說明在 `PetFinder/Store/DebugLaunch.swift`。

---

## 功能對照（規格書 → 程式）

| 規格書 / 線框圖 | 畫面 | 主要程式 |
|---|---|---|
| 遺失區（首頁）：72 小時遺失文、搜尋、懸賞標籤 | 底部「遺失區」 | `Views/Home/HomeView.swift` |
| 飼主發文 → 強制彈出黃金 24 小時搜救指南 | 首頁右下「發布協尋」 | `Views/Home/NewLostPostView.swift` |
| 寵物詳情（咪咪，公，2歲，最後位置、特徵、主人留言、懸賞） | 點任一張卡片 | `Views/Home/LostPostDetailView.swift` |
| 二階段篩選（地區/類別/時間 → 項圈/毛色/特殊標記），確認後跳到地圖 | 搜尋列右邊的篩選鈕 | `Views/Home/FilterView.swift` |
| 路人隨手拍：強制原生相機、時間/GPS/裝置 ID 防弊浮水印 | 中間橘色大圓鈕 | `Views/Capture/QuickCaptureView.swift`、`Services/Watermark.swift` |
| AI 特徵提取與相似度比對（≥ 75% 主動推播） | 送出協尋文或目擊後自動執行 | `Services/PetAI.swift`、`Services/MatchingEngine.swift` |
| 聊天區（AI 助理）：情況①配對卡片【是/否】、情況②無配對、路人感謝訊息 | 右上角訊息鈕 | `Views/Chat/ChatViews.swift` |
| 地圖：紅框遺失、黃框目擊、防雜亂聚合、底層彈窗 | 底部「地圖」 | `Views/Map/MapSearchView.swift` |
| 路徑分析：依時間順序 + 貓狗習性畫出可擬路徑、漸層色代表時間 | 詳情頁 / 地圖彈窗「路徑分析」 | `Services/PathPredictor.swift`、`Views/Map/PathAnalysisView.swift` |
| 路人拍的全部走失寵物：貓/狗/其他、依縣市分組的瀑布流 | 底部「路人拍的」 | `Views/Sightings/SightingsWallView.swift` |
| 浪浪領養 vs 社區散養分開、右下橘色＋、「有什麼新消息嗎？」 | 底部「浪浪領養」 | `Views/Community/*.swift` |
| 個人中心（TeeTee、Level、Coin、修改資料）、精簡任務區、每日打卡月曆 | 右上角頭像 | `Views/Profile/*.swift` |
| Coin 不能換現金：置頂券、加碼懸賞、合作店家折價券 | 我的 → Coin | `Views/Profile/TasksAndRewardsViews.swift` |

---

## 3 分鐘 Demo 流程

1. **路徑分析**：首頁點「咪咪」→「路徑分析」。3 個飼主已確認的目擊點依時間串成漸層線，虛線是推算的移動方向，橘色圓圈是建議搜尋範圍。
2. **地圖聚合**：地圖上南屯區有一個黃框「2」，代表兩位路人拍到同一隻黃狗，AI 把它們聚合成一個錨點（線索都保留）。
3. **完整的雙端 AI 配對**（最重要）：
   1. 首頁「發布協尋」→ 上傳一張貓或狗的照片 → 發布 → 跳出**黃金 24 小時搜救指南** → 訊息區收到「很抱歉目前資料庫尚未有相符…」（情況②）。
   2. 按中間相機，拍**同一隻**寵物的另一張照片（模擬器：從相簿選）→ 照片自動加上浮水印、AI 預填物種與毛色 → 送出。
   3. AI 助理推播「**AI 為您直擊疑似您的寵物！**」配對卡片（情況①），按「**是，這是我的寵物**」→ 解鎖回報者聯絡方式、目擊點加入路徑分析。因為回報者也是自己，會拿到「有效目擊回報」的 50 Coin。
4. **任務與 Coin**：我的 → 每日登入（打卡月曆）→ 任務區「領取」→ Coin → 兌換置頂券，協尋文會置頂。
5. 想重來：我的 → 右上角 ⋯ → 登出並重置示範資料。

---

## 技術說明

### AI 影像比對（`PetAI.swift`、`MatchingEngine.swift`）
在手機上執行，不需要伺服器：
1. **YOLOv8n-seg**（Core ML 分割模型）找出畫面中的貓或狗，取信心度最高的一隻，並算出牠的輪廓；輪廓外塗灰（去背），再依方框外擴 8% 裁切，同時做簡易毛色初判。照片先等比縮放、補灰邊成 640×640，與 Python／Ultralytics 相同。
2. **ResNet50**（ImageNet V2 權重，拿掉分類層）把去背後的影像轉成 2048 維特徵向量。
3. 影像相似度 = 兩張照片特徵向量的**餘弦相似度**。
4. 綜合分數 = **影像相似度 40% + 結構化特徵 60%**。結構化特徵 = 毛色 35%、項圈 10%、剪耳 10%、距離 25%、時間 20%，物種不同直接 0 分。分數 **≥ 75%** 就主動推播。

兩個模型放在 `PetFinder/AIModels/`，由 `AIModel/export_coreml.py` 從 PyTorch 轉換，已驗證輸出與 PyTorch 一致（咪咪兩張照片：PyTorch 43.61%、Core ML 43.66%、App 45.18%）。Mac 上的 `AIModel/compare.py`、`evaluate.py` 用同一套模型與前處理，所以測試報告的數字可以直接對應 App。

ResNet50 是 ImageNet 通用特徵，不是專門訓練的「寵物身分辨識」：團隊 12/14 的 20 張照片測試（裁切）中，同一隻平均 54.02%、不同隻 22.70%；12/22 的 11 張照片測試（去背）中，同一隻平均 73.4%、不同隻 26.3%，但兩隻長得很像的柯基仍有一對 71.5%。所以影像只佔 40%。之後若換成專門訓練的模型，重新執行 `export_coreml.py` 即可，App 程式不用改。

### 防弊浮水印（`Watermark.swift`）
拍照後立刻把時間、GPS、裝置 ID（`identifierForVendor`）畫進照片像素，再加上斜向重複的淡浮水印，並用 SHA-256 產生驗證碼。照片存的是加了浮水印的版本，AI 比對則用原圖，避免浮水印干擾。

### 地圖動態路徑渲染（`PathPredictor.swift`）
1. 走失點與目擊點依時間排序，用 Catmull-Rom 曲線平滑串接（漸層色：舊 → 新）。
2. 取最近 3 段的加權速度向量做運動學外插：貓速度上限 0.3 km/h、會躲藏所以打 6 折、路徑較曲折；狗上限 1.5 km/h、方向穩定。
3. 搜尋半徑隨「距最後目擊的時間」擴大：貓 200 m + 40 m/h（最多 1 km），狗 400 m + 250 m/h（最多 5 km）。
4. 可切換「吸附到實際道路」：用 Apple 地圖步行路線，讓路徑貼著馬路走（需要網路）。

### 防雜亂聚合（`TrackAggregator`）
同物種、毛色相近、600 公尺內、48 小時內的目擊合併成一個錨點（顯示數量），但每筆線索都保留，點進去可以逐筆比對。

### 資料（`Store/AppStore.swift`）
`AppStore` 是畫面唯一的資料來源，同時存一份 JSON 在手機當離線快取。登入 Firebase 後，每個寫入動作（發協尋、回報目擊、確認配對、新增動態…）都會同步寫到 Firestore（`Services/CloudService.swift`），其他手機的變更也會即時回到 `AppStore`。資料欄位就是 `Models/PetModels.swift` 裡的各個 `struct`，直接用 Codable 存進 Firestore。

---

## 還需要後端（或付費方案）才能完成的部分

| 功能 | 目前做法 | 正式版需要 |
|---|---|---|
| App 關掉時也收到配對推播 | App 開著或在背景時，即時同步後在手機上比對並通知 | Cloud Functions + APNs（Blaze 方案） |
| 回報者聯絡方式保密 | 存在目擊文件裡，畫面上飼主確認後才顯示 | 改放在只有飼主能讀的子集合，或由 Cloud Functions 轉交 |
| 定時社群爬蟲（FB、PTT、Dcard、Threads、政府協尋網） | 示範資料中有 4 筆「爬蟲匯整」的目擊，畫面已能顯示來源 | 後端排程程式寫入同一張 `sightings` 表，`source` 欄位標示來源 |
| 匿名通話 | 提示說明 | 中繼號碼服務 |
| 新協尋文通知附近用戶 | 首頁顯示「你附近 2 公里內有 N 起走失案件」 | 後端依位置推播 |

**地圖**：簡報寫的是 Google Maps API，這裡改用 Apple MapKit（免金鑰、免費、SwiftUI 原生支援漸層路徑線）。如果一定要用 Google Maps，可以用 Google Maps iOS SDK 替換 `MapSearchView` 與 `PathAnalysisView`。

---

## 專案結構

```
PetFinder/
├── PetFinder.xcodeproj
├── Firebase/                       Firestore / Storage 安全規則（firebase deploy 用）
├── AIModel/                        Python：YOLOv8 + ResNet50 比對、辨識率測試報告、轉換 Core ML
└── PetFinder/
    ├── PetFinderApp.swift          App 進入點
    ├── Assets.xcassets             App 圖示、主色
    ├── AIModels/                   YOLOv8nSeg、PetResNet50（Core ML 模型）
    ├── Models/                     資料模型、篩選條件、台灣縣市
    ├── Services/                   AI、浮水印、定位、推播、比對、路徑推算、Firebase（CloudService）
    ├── Store/                      AppStore（資料中心）、示範資料、搜救指南與小知識
    └── Views/
        ├── RootView.swift          自訂底部導覽列（中間大圓鈕拍照）
        ├── Auth/                   Firebase 登入／註冊
        ├── Home/                   遺失區、詳情、發布協尋、二階段篩選
        ├── Map/                    地圖搜尋、路徑分析
        ├── Capture/                隨手拍回報
        ├── Sightings/              路人拍的全部、目擊詳情
        ├── Community/              浪浪領養 / 社區散養
        ├── Chat/                   訊息、AI 助理
        ├── Profile/                個人中心、任務、打卡、Coin、設定
        └── Components/             共用元件
```

專案使用 Xcode 16 起的「資料夾同步」格式：在 `PetFinder/` 資料夾裡新增 `.swift` 檔，Xcode 會自動加入編譯，不用手動拖進專案。
