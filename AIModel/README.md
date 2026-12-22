# AI 模型環境：YOLOv8 + ResNet50 寵物照片比對

目前的做法：**YOLOv8 去背（只留下寵物、背景塗灰）→ ResNet50 轉成特徵向量 → 餘弦相似度**。
同一套模型同時用在兩個地方：

| 用在哪裡 | 做什麼 | 程式 |
|---|---|---|
| **iOS App** | 路人拍照、飼主發文時，在手機上即時比對（Core ML，模擬器也能跑） | `PetFinder/Services/PetAI.swift` + `PetFinder/AIModels/*.mlpackage` |
| **Mac（Python）** | 比對兩張照片、產生辨識率測試報告、轉換模型給 App | 這個資料夾 |

| 步驟 | 模型 | 說明 |
|---|---|---|
| 偵測、去背 | YOLOv8n-seg（Ultralytics，COCO 預訓練的分割模型） | 只找貓、狗，取信心度最高的一隻；輪廓外塗灰，再依方框外擴 8% 裁切；照片先等比縮放、補灰邊成 640×640 |
| 特徵向量 | ResNet50（torchvision ImageNet V2 權重，拿掉分類層 fc） | 短邊縮到 224、取中間 224×224 → 2048 維、L2 正規化 |
| 相似度 | 餘弦相似度 | App 的綜合分數 = 影像 40% + 毛色／項圈／剪耳／距離／時間 60%，≥ 75% 推播 |

另外保留 CLIP、DINOv2 兩種模型和「裁切」（YOLOv8n 偵測模型的方框，不去背）前處理，方便在測試報告裡一起比較。

---

## 在 VS Code 使用

用 VS Code 打開 `~/Desktop/專題/PetFinder` 資料夾，會自動選好這個資料夾的 Python 環境（設定在 `.vscode/settings.json`）。
如果沒有自動選：按 ⌘⇧P →「Python: Select Interpreter」→ 選 `AIModel/.venv/bin/python`。
之後在 VS Code 的終端機執行下面的指令即可。

---

## 第一次安裝（每台 Mac 做一次）

需要 Python 3.12 以上（這台用 3.14.3）。在終端機進到這個資料夾：

```bash
cd ~/Desktop/專題/PetFinder/AIModel
```

```bash
python3 -m venv .venv
```

```bash
.venv/bin/python -m pip install -r requirements.txt
```

```bash
.venv/bin/python download_weights.py
```

- 套件約 1.2 GB、模型權重約 800 MB，全部放在這個資料夾裡（`.venv/`、`weights/`），刪掉資料夾就清乾淨。
- Apple Silicon 的 Mac 會自動用 GPU（MPS）運算。
- 如果下載模型卡住不動：程式已預設關掉 Hugging Face 的 xet 傳輸（這台 Mac 實測會卡住），改用一般 HTTP 下載。

---

## Windows 第一次安裝

1. 到 [python.org](https://www.python.org/downloads/) 安裝 Python 3.12 以上，安裝畫面要勾 **Add python.exe to PATH**
2. 在 VS Code 打開整個 `2026ai_pets` 資料夾，開終端機（PowerShell）依序執行：

```powershell
cd AIModel
```

```powershell
py -m venv .venv
```

```powershell
.venv\Scripts\python -m pip install -r requirements.txt
```

```powershell
.venv\Scripts\python download_weights.py
```

3. 按 Ctrl+Shift+P →「Python: Select Interpreter」→ 選 `AIModel\.venv\Scripts\python.exe`
4. 測試照片沒有放上 GitHub，跟組員拿到後放進 `AIModel\photos\`（格式見 [`photos/README.md`](photos/README.md)）

- 左邊 ▷ 加小蟲圖示裡的「比對兩張照片」「辨識率測試報告」在 Windows 也能直接用（`.vscode/launch.json` 已經設好 Windows 的路徑）。
- 沒有 NVIDIA 顯示卡的話用 CPU 運算，會比 Mac 慢，但結果一樣。
- 「轉換模型放進 App」（`export_coreml.py`）只能在 Mac 上跑，因為 Core ML 是 Apple 的格式。

---

## 比對兩張照片

```bash
.venv/bin/python compare.py photos/咪咪/坐著.jpg photos/咪咪/趴著.jpg
```

- 預設用 ResNet50，會列出三種前處理（整張照片／YOLO 裁切／YOLO 去背）的相似度。App 用的是「YOLO 去背」。
- 加 `--backbone clip` 或 `--backbone dinov2` 改用其他模型；加 `--save-crops` 會把去背／裁切後的影像存到 `output/crops/`，方便檢查 YOLO 有沒有框對、去背乾不乾淨。
- 支援 iPhone 的 HEIC 照片。

**實測：咪咪坐著 vs 趴著（同一隻貓、不同姿勢與背景），YOLOv8n-seg 去背 + ResNet50**

| 在哪裡算 | 相似度 |
|---|---|
| Mac：PyTorch 原始模型（`compare.py` 的 mask） | 43.61% |
| Mac：轉換後的 Core ML 模型 | 43.66% |
| App（模擬器，坐著 貓 88%、趴著 貓 62%） | 45.18% |

- App 去背後的影像和 Python 幾乎一模一樣（App 依遮罩機率逐點去背，Python 依輪廓多邊形填色，邊緣略有不同），相似度差 1.5 個百分點以內。
- App 會先把照片等比縮放、補灰邊成 640×640（與 Ultralytics 相同）再交給 YOLO。實測如果交給 iOS Vision 直接拉伸，偵測結果會和 Python 不同。
- **三個 YOLO 模型在趴著那張的表現**：偵測模型 YOLOv8n 只框到貓的一部分（貓 29%）；YOLOv8s 框到整隻但**認成狗**（89%）；分割模型 **YOLOv8n-seg 框到整隻、而且是貓**（App 62%）。物種錯會讓配對分數直接變 0，所以目前用 YOLOv8n-seg。

**12/22 測試（8 隻、17 張、同一隻 13 對／不同隻 123 對；報告在 `output/report_20261222_143505/`）**

| 組合 | 同一隻平均 | 不同隻平均 | 75% 命中率 | 75% 誤判率 | AUC | 以圖搜圖 Top-1 |
|---|---|---|---|---|---|---|
| ResNet50 + YOLO 去背（App 用的） | 68.8% | 26.7% | 38.5%（5/13） | 2.4%（3/123） | 0.940 | 60.0% |
| ResNet50 + YOLO 裁切 | 59.0% | 24.5% | 15.4% | 0.8% | 0.931 | 80.0% |
| DINOv2 + 整張照片 | 50.2% | 13.3% | 7.7% | 0.0% | 0.944 | 73.3% |

- **最容易認錯的是「同品種、同花色、不同隻」**：兩隻虎斑貓（`小咪` vs `貓大師`）最高 82.9%，3 對超過 75%（就是表中 3 筆誤判）；兩隻柯基（`同款柯基` vs `同款柯基2`）最高 71.5%。
- **同一隻但分數低的**：`鐵觀音`（黑狗，有兩張在遠處、在畫面裡很小）47.6%~56.4%；`咪咪` 坐著 vs 趴著（姿勢差很多）43.6%。
- 只看影像時，最佳門檻是 44%（命中 100%、誤判 16.3%），代表影像本身分不乾淨，所以 App 的綜合分數只讓影像佔 40%，另外 60% 靠毛色、項圈、剪耳、距離和時間。
- 樣本仍少，數字只能當初步參考。

12/14 團隊的 20 張照片測試（ResNet50，190 對）：同一隻平均 54.02%、不同隻 22.70%。所以影像只佔綜合分數的 40%，另外 60% 靠毛色、項圈、剪耳、距離和時間。

---

## 辨識率測試報告

把照片照這樣放進 `photos/`（一隻寵物一個資料夾）：

```
photos/
  咪咪/   坐著.jpg  趴著.jpg  3.heic
  小黃/   a.jpg  b.jpg  c.jpg
  ...
```

```bash
.venv/bin/python evaluate.py
```

只想測 ResNet50 加 `--backbones resnet50`。報告會產生在 `output/report_日期時間/`：

- `report.md`：結果總表（同隻／不同隻平均、75% 門檻的命中率與誤判率、最佳門檻、AUC、以圖搜圖 Top-1／Top-3）與自動挑出的最佳組合
- `distributions.png`：每種組合的分數分布圖
- `roc.png`：ROC 曲線
- `pairs.csv`：每一對照片的分數（Excel 可開）

**拍照建議**：至少 10 隻寵物、每隻 3~5 張，同一隻要在不同時間、地點、角度拍，才接近路人實際拍到的情況。

---

## 更新 App 裡的模型

要換 App 用的 YOLO 模型，改 `petmatch.py` 裡的 `YOLO_SEGMENTER`（例如 `"yolov8s-seg.pt"`）；換了模型或 ResNet50 權重之後，要重新轉成 Core ML 放進 App。
coremltools 的預測功能只支援 Python 3.13 以下，所以轉換用另一個 Python 3.12 環境（第一次要建立）：

```bash
.venv/bin/python -m pip install uv
```

```bash
.venv/bin/uv venv .venv-coreml --python 3.12
```

```bash
.venv/bin/uv pip install --python .venv-coreml/bin/python -r requirements-coreml.txt
```

之後每次轉換：

```bash
.venv-coreml/bin/python export_coreml.py
```

它會把 `YOLOv8nSeg.mlpackage`（13.9 MB）和 `PetResNet50.mlpackage`（47 MB）放進 `../PetFinder/AIModels/`（自動移除舊的 YOLO 模型），並用咪咪的兩張照片確認 Core ML 與 PyTorch 的輸出一致。接著在 Xcode 重新執行 App 即可。

---

## 檔案

| 檔案 | 用途 |
|---|---|
| `petmatch.py` | 核心：偵測、裁切／去背、特徵向量（ResNet50 模型定義也在這裡）、餘弦相似度 |
| `compare.py` | 比對兩張照片 |
| `evaluate.py` | 產生辨識率測試報告 |
| `export_coreml.py` | 把 YOLOv8n-seg、ResNet50 轉成 Core ML 放進 App |
| `download_weights.py` | 第一次使用前下載模型權重 |
| `requirements.txt` | 一般環境的套件版本（Python 3.14） |
| `requirements-coreml.txt` | 轉換環境的套件版本（Python 3.12） |
| `photos/` | 測試照片 |
| `output/` | 報告與去背／裁切影像（可隨時刪除） |
