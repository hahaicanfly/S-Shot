# S-Shot

[![Latest Release](https://img.shields.io/github/v/release/hahaicanfly/S-Shot?display_name=tag)](https://github.com/hahaicanfly/S-Shot/releases/latest)
[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-blue)](https://github.com/hahaicanfly/S-Shot/releases/latest)
[![Universal Binary](https://img.shields.io/badge/arch-Apple%20Silicon%20%26%20Intel-informational)](https://github.com/hahaicanfly/S-Shot/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

> [English](README.md) | 繁體中文

S-Shot 是一款原生的 macOS 15+ 選單列截圖與螢幕錄影應用程式，以 Swift 6、AppKit/SwiftUI、ScreenCaptureKit 與 Vision 打造。零第三方套件相依，所有截圖、錄影、標註與 OCR 皆 100% 在本機執行、無遙測且無背景自動連線，僅於你主動點擊「檢查更新…」時查詢 GitHub Releases 公開 API。介面支援繁體中文與 English，以及跟隨系統／淺色／深色外觀。

## 安裝方式

### 下載 DMG

1. 前往 [**GitHub Releases**](https://github.com/hahaicanfly/S-Shot/releases/latest) 下載最新的 `S-Shot-<version>.dmg`（Apple Silicon 與 Intel 通用 Universal 版本，需 macOS 15.0 以上）。
2. 打開 DMG 並將 `S-Shot.app` 拖入 `/Applications` 資料夾。

### 使用 Homebrew 安裝

```bash
brew tap hahaicanfly/sshot
brew install --cask sshot
```

日後升級版本：

```bash
brew upgrade --cask sshot
```

### 首次啟動（Gatekeeper 與權限說明）

目前公開發佈版採用固定自簽憑證簽章，尚未經過 Apple 公證：

1. macOS Gatekeeper 會在首次開啟未公證下載檔時予以阻擋；請先打開 S-Shot 一次，再到 **系統設定 > 隱私權與安全性** 點擊 **仍要打開**，或在終端機移除一次隔離標記：

   ```bash
   xattr -dr com.apple.quarantine /Applications/S-Shot.app
   ```

2. 首次進行截圖或錄影時，請依提示於 **系統設定 > 隱私權與安全性 > 螢幕錄製** 允許 S-Shot。由於公開版共用同一張簽章憑證與 Bundle ID（`com.sshot.app`），日後更新版本時螢幕錄製權限會自動保留。

## 功能特色

### 截圖與區域選取

- **截圖模式**：區域截圖（可跨螢幕選取，混合縮放螢幕會以最高縮放比例輸出）、全螢幕截圖（游標所在螢幕）、視窗截圖（可選是否包含視窗陰影），以及延時截圖（3 / 5 / 10 秒，並於選單列圖示倒數）。
- **凍結畫面與微調**：先凍結所有螢幕畫面再框選區域；放開後可透過 8 個控制點調整大小、框內拖曳移動或框外重新框選。按 `Enter`、框內雙擊或「截取」按鈕確認，按 `Esc` 或右鍵取消。
- **放大鏡、比例預設與邊緣吸附**：選取時顯示輸出像素尺寸、游標放大鏡與座標／sRGB HEX 色碼；支援長寬比預設（`1:1`、`4:3`、`3:2`、`16:9`、`9:16`、自訂 `W:H`）、固定解析度預設（`1280 × 720`、`1920 × 1080`、`1080 × 1920`）、可編輯的寬高像素欄位，以及背景建立的畫面邊緣吸附（按住 `Option` 暫停吸附）。
- **原畫質輸出**：Retina 擷取不重新取樣，輸出 PNG（預設）或 JPG（品質 0.9）並寫入 DPI 中繼資料（`72 × 螢幕縮放`）。預設存至 `~/Pictures/S-Shot`（可更改），檔名為 `S-Shot yyyy-MM-dd HH.mm.ss.<ext>`，同秒重複自動加上 ` (2)`、` (3)`；可選擇開啟截圖音效（預設關閉）。

### 捲動截圖

- 在單一螢幕的即時畫面（不凍結）上框選區域後，以觸控板或滑鼠滾輪手動往下捲動，S-Shot 會增量拼接新出現的內容，長圖最高可達 30,000 像素。
- 頂端固定標頭只保留一次、自動裁除右側捲軸條，對不上時提示「請往回捲一點」，完成後與一般截圖同樣進入預覽卡片、剪貼簿與標註流程。

### 開啟既有圖片

- 可透過選單列「開啟圖片…」（選單展開時支援 `⌘O`）、Finder 的「打開檔案的應用程式 > S-Shot」，或把圖片拖曳到 Finder 中的 `S-Shot.app` 圖示（若自行釘選至 Dock 亦可拖入；S-Shot 執行時不顯示 Dock 圖示）直接進入標註視窗，支援多選與冷啟動開檔。
- 支援 ImageIO 可解碼的所有點陣圖格式（PNG、JPEG、HEIC、TIFF、GIF 第一格、BMP、WebP 等），自動套用 EXIF 方向、將灰階／CMYK／16 位元／浮點影像轉為 sRGB 8 位元，並依 144 / 216 DPI（±1）推算 Retina 縮放比。
- 原始檔案在任何操作下皆不會被寫入、改名或刪除；開啟圖片時不改動剪貼簿，直到按下「完成」才依設定存成新檔或複製。此功能不需要螢幕錄製權限。

### 標註、文字辨識與釘選

- **標註工具**：畫筆、螢光筆、箭頭、矩形、橢圓、編號標記（自動遞增）、文字（小 / 中 / 大）、遮蔽（馬賽克／模糊／純色黑）、聚光燈（多塊聚光燈合成單層暗化遮罩），以及元件級橡皮擦。
- **編輯與歷史紀錄**：在任何工具下直接點選移動、縮放、調整樣式、雙擊文字重新編輯或刪除既有標註；無限次數撤銷／重做（`⌘Z` / `⇧⌘Z`）；整張圖片「反相」與標註共用同一條撤銷時間軸；支援畫布縮放與平移（`⌘+`、`⌘-`、`⌘0` 或觸控板捏合）。
- **本機 OCR 與 QR Code 掃描**：以本機 macOS Vision 辨識整張或框選區域的文字（系統語言、繁體中文、英文；優先使用 accurate 模式，逾時 10 秒自動切換 fast 備援）。同步偵測 QR Code，可複製內容或在二次確認對話框後開啟 `http` / `https` 連結。
- **釘選到螢幕**：將任意截圖或標註成品釘選為無邊框置頂浮動視窗（可跨桌面與全螢幕 App 顯示）。支援拖曳移動、10%–800% 縮放（捏合、`⌥` / `⌘` + 滾輪或 `⌘+` / `⌘-` / `⌘0`）、右鍵或 `⌘C` / `⌘S` / `⌘W` 複製／儲存／關閉，以及 `Esc` 或雙擊關閉。

### 連續截圖與預覽卡片

- 每次截圖會立即複製到剪貼簿，並在螢幕右下角堆疊為不搶焦點的預覽卡片（除非啟用「截圖後跳過標註」）。標註視窗開啟期間仍可持續截圖。
- 滑鼠懸停於卡片堆疊上即可展開列表（顯示截圖時間與輸出像素尺寸），可單張進行「編輯」（即時同步標註至剪貼簿）、「儲存」、「釘選」、「捨棄」，或執行批次「全部儲存」／「全部捨棄」（需在 3 秒內二次確認）。所有卡片皆不會被錄進或截進畫面。
- 尚有未處理卡片時結束 S-Shot，會詢問「全部儲存後結束」、「直接結束」或「取消」；選單列亦列出最近 5 筆已儲存的截圖，並提供手動「檢查更新…」項目。

### 螢幕錄影與 GIF 匯出

- 可錄製單一螢幕的指定區域（即時畫面選取，像素取偶數）或全螢幕為 MP4（H.264，不錄聲音），支援 30 / 60 fps、顯示游標、點擊標示與錄影紅框。
- 透過螢幕上可拖曳的控制列（不會被錄進影片）隨時暫停與繼續，結束後自動將多個片段接合成單一 MP4。
- 從錄影小卡開啟「錄影編輯視窗」，可預覽播放、剪輯起訖點（最短 0.2 秒）並匯出為 **MP4** 或 **GIF**（10 / 20 / 50 fps、1x / 2x 尺寸、可選是否循環播放，且自動合併連續相同影格以縮小檔案）。匯出過程先寫入暫存檔再原子換名、不覆蓋既有檔案，啟動時亦會清理過期暫存檔。

## 系統需求與權限

- **作業系統**：macOS 15.0 或以上版本（Apple Silicon 與 Intel Universal 雙架構；使用 ScreenCaptureKit 與 `SCRecordingOutput`）。
- **建置工具** *（僅從原始碼編譯時需要）*：Swift 6 / Command Line Tools（或 Xcode），無任何第三方相依套件。
- **螢幕錄製權限**：首次截圖或錄影時引導至 `系統設定 > 隱私權與安全性 > 螢幕錄製` 授權；授權後自動偵測，必要時提供一鍵重新啟動。
  - 全域快捷鍵使用 Carbon `RegisterEventHotKey`，**不需要輔助使用權限**。
  - **開啟圖片…** **不需要**螢幕錄製權限。
- **隱私保障**：截圖、錄影、標註與 OCR 皆完全本機運算，不傳送分析資料、不上傳雲端、無任何背景網路連線；僅在使用者主動點擊「檢查更新…」時，對 GitHub Releases 公開 API 發送單次無快取請求。

## 快捷鍵

### 全域快捷鍵

| 預設快捷鍵 | 功能 |
|---|---|
| `⌥⇧3` | 全螢幕截圖 |
| `⌥⇧4` | 區域截圖 |
| `⌥⇧5` | 開始／停止螢幕錄影 |
| *（未設定）* | 視窗截圖（可在「設定 > 快捷鍵」指定） |
| *（未設定）* | 捲動截圖：開始，或完成進行中的那一次（`Esc` 取消） |

所有全域快捷鍵皆可在「設定 > 快捷鍵」中變更、清除或恢復預設值；在選單列選單展開時按 `⌘O` 可開啟圖片選擇視窗。

### 標註視窗快捷鍵

| 快捷鍵 | 功能 |
|---|---|
| `P` | 畫筆 |
| `H` | 螢光筆 |
| `A` | 箭頭 |
| `R` | 矩形 |
| `E` | 橢圓 |
| `N` | 編號 |
| `T` | 文字 |
| `M` | 遮蔽（馬賽克／模糊／純色） |
| `S` | 聚光燈 |
| `X` | 橡皮擦 |
| `1` / `2` / `3` | 線寬（2 / 4 / 8 pt） |
| `⌘Z` / `⇧⌘Z` | 撤銷／重做 |
| `⌘+` / `⌘-` / `⌘0` | 放大／縮小／適合視窗 |
| `Delete` | 刪除已選取的標註 |
| `Enter` | 完成（輸出） |
| `Esc` | 取消（捨棄這次標註，保留預覽卡片） |

## 設定

固定大小的「設定」視窗分為四個分頁：

| 分頁 | 設定項目 |
|---|---|
| **一般** | 完成後動作（複製並儲存／只複製／只儲存）、截圖後跳過標註直接輸出、開機時自動啟動、外觀（跟隨系統／淺色／深色，立即生效）、語言（跟隨系統／繁體中文／English，重新啟動後生效） |
| **截圖** | 圖片格式（PNG / JPG）、存檔資料夾（預設 `~/Pictures/S-Shot`）、視窗截圖包含陰影、選取時吸附到畫面邊緣、截圖時播放音效 |
| **錄影** | 顯示滑鼠游標、點擊時標示、影格率（30 / 60 fps）、錄影時顯示紅框；GIF 預設 fps（10 / 20 / 50）、輸出尺寸（1x / 2x）、循環播放 |
| **快捷鍵** | 區域截圖、全螢幕截圖、視窗截圖、捲動截圖、螢幕錄影；顯示 macOS 系統快捷鍵衝突提示開關；恢復預設快捷鍵 |

## 從原始碼建置

### 1. 建置應用程式（.app）

若希望重新編譯打包後不必重新授予螢幕錄製權限，可先執行一次本機憑證建立腳本（否則 `scripts/build-app.sh` 會退回 ad-hoc 簽章）：

```bash
# 選用（建議）：執行一次以固定本機簽章身分，重編後免重授權螢幕錄製權限
scripts/create-signing-cert.sh

# 建置 build/S-Shot.app（預設為 release；可傳入 "debug" 或 "--universal"）
scripts/build-app.sh

# 啟動 S-Shot（常駐於頂部選單列，無 Dock 圖示）
open build/S-Shot.app
```

可視需要將 `S-Shot.app` 複製到 `/Applications`。若 Finder 右鍵「打開檔案的應用程式」未立即顯示 S-Shot，請先開啟 App 一次讓 Launch Services 登錄文件關聯。

### 2. 打包 Universal DMG

```bash
scripts/package-dmg.sh
```

此指令會產出 Universal（`x86_64` + `arm64`）版本的 `build/S-Shot-<version>.dmg` 與 `build/SHA256SUMS.txt`。CI 自動發佈與 Homebrew Tap 設定請參閱 [docs/RELEASING_zh.md](docs/RELEASING_zh.md)。

### 3. 執行單元測試

```bash
swift build && swift test
swift test --enable-code-coverage
```

## 專案架構

```text
SShotCore  <──  SShotRecordCore  <──  SShotRecord  <──  SShotApp
   ^───────────────────────────────────────────────────────┘
```

核心邏輯集中在 `Sources/SShotCore/` 與 `Sources/SShotRecordCore/`，可不依賴 UI 或系統擷取 API 直接進行單元測試；`Sources/SShotCore/` 不會引入任何錄影模組，`Sources/SShotApp/` 則作為薄層系統轉接。

| 模組 | 職責 |
|---|---|
| `Sources/SShotCore/` | 截圖幾何與命名、選取預設與邊緣吸附、標註模型與算圖、OCR/QR、捲動拼接、圖片匯入與手動檢查更新邏輯（由 `Tests/SShotCoreTests/` 測試） |
| `Sources/SShotRecordCore/` | 錄影狀態機、剪輯範圍、GIF 影格時序與合併、錄影設定與過期暫存檔篩選（由 `Tests/SShotRecordCoreTests/` 測試） |
| `Sources/SShotRecord/` | `SCStream` / `SCRecordingOutput` 轉接、MP4 片段接合與剪輯、GIF 匯出、捲動截圖取樣來源與錄影介面（由 `Tests/SShotRecordTests/` 測試） |
| `Sources/SShotApp/` | 選單列 App 殼層：ScreenCaptureKit 擷取橋接、選取覆蓋層、標註視窗、預覽卡片堆疊、釘選視窗、設定視窗、手動更新流程與 Carbon 全域快捷鍵 |

每個 target 皆內含各自的 `en.lproj` 與 `zh-Hant.lproj` 語系資源檔；`scripts/` 目錄提供建置打包、本機簽章憑證、Universal DMG 製作、Homebrew Cask 產生與圖示產生腳本（`scripts/build-app.sh`、`scripts/create-signing-cert.sh`、`scripts/package-dmg.sh`、`scripts/render-cask.sh`、`scripts/make-app-icon.sh`）。

## 已知限制

- **螢幕錄影**：不錄製系統聲音或麥克風，不支援視窗錄影、跨螢幕錄影與影片標註。
- **捲動截圖**：第 1 階段僅支援單一螢幕手動往下捲動（高度上限 30,000 像素），不支援自動捲動、橫向或跨螢幕捲動、底部固定橫幅／側邊欄及動態影片區域。進行中會暫時透過 Carbon 註冊無修飾鍵的 `Esc` 供取消使用，結束或取消後即解除。
- **開啟圖片**：僅支援點陣圖（不支援 PDF / SVG）；多影格或多頁檔案僅讀取第一格；單邊上限 30,000 像素且總像素上限 160,000,000。
- **語系支援**：僅提供繁體中文（`zh-Hant`）與 English，切換語言後需重新啟動 S-Shot 才會生效。
- **簽章與散佈**：GitHub 公開發佈版目前採用固定自簽憑證而非 Apple 公證，首次開啟須依 Gatekeeper 流程允許一次，但日後升級版本會自動保留螢幕錄製權限；CI 亦已預留 Apple 公證掛鉤（見 `docs/RELEASING_zh.md`）。本專案不實作 Sparkle 等背景自動更新，僅提供手動「檢查更新…」與 Homebrew 升級。

## 相關文件

| 文件 | 說明 |
|---|---|
| `docs/specs/SPEC-sshot.md` | 產品規格書（Spec v1.9，含 FR / NFR 追溯編號） |
| `docs/RELEASING_zh.md` | GitHub Actions 發佈管線、路線 A／B 簽章與 Homebrew Tap 設定指南 |
| `agent_docs/TECHNICAL-REFERENCE.md` | 系統架構、模組清單與技術實作細節 |
| `docs/specs/MANUAL-CHECKLIST.md` | macOS 實機整合手動驗證清單 |
| `CLAUDE.md` / `GEMINI.md` | AI 輔助開發規範與倉庫慣例（完整索引見 `docs/INDEX.md`） |

## 授權條款

採用 [MIT License](LICENSE) 釋出。
