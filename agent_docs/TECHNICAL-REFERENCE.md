# S-Shot — Technical Reference

> AI agent 技術百科。架構大改後同步更新。最後更新:2026-12-23(F-023 / Spec v1.9)。

## 1. Project Overview
**Core mission**: macOS 選單列截圖與錄影 App —— 區域(可跨螢幕)/全螢幕/視窗截圖、延時截圖、標註(畫筆、箭頭、矩形、橢圓、螢光筆、編號、文字、馬賽克/模糊)、OCR,完成後依設定複製到剪貼簿及/或存檔;捲動截圖(手動往下捲、自動拼成長圖,F-021 第 1 階段);開啟既有圖片檔進入標註(F-022);區域/全螢幕錄影(MP4,可暫停)並可轉 GIF;手動檢查 GitHub Releases 更新(F-023);介面支援繁體中文 / English 與淺色 / 深色。最低 macOS 15。
**Spec**: `docs/specs/SPEC-sshot.md` v1.9(FR-/NFR- 編號為測試追溯依據)。
**Current version**: 由 `SSHOT_VERSION` 或最新 `vX.Y.Z` tag 注入 `CFBundleShortVersionString`(無 tag 時 `0.0.0`),`CoreInfo.version` 改從 `Bundle.main` 讀取;Bundle ID 維持 `com.sshot.app`;MIT 授權(`LICENSE`)。功能對應 Spec v1.9(ExecPlan F-006 ~ F-023)。

## 2. Tech Stack
| Layer | Technology | Notes |
|------|------|------|
| Language | Swift 6.4,所有 target 皆 Swift 6 language mode | Xcode 27 |
| UI | AppKit + SwiftUI | 選單列 App (LSUIElement) |
| Capture | ScreenCaptureKit | 最低 macOS 15(`Package.swift` `.macOS(.v15)`、`LSMinimumSystemVersion` 15.0) |
| Recording | `SCStream` + `SCRecordingOutput`(系統寫 MP4/H.264)、AVFoundation 接合暫停片段、ImageIO 轉 GIF | 不錄聲音;無第三方相依 |
| Localization | 每個 target 目錄下 Resources 資料夾內 en 與 zh-Hant 兩個 .lproj 的 Localizable.strings(例如 `Sources/SShotCore/Resources/en.lproj/Localizable.strings`);`String` 取字走各 target 的 `L10n` | 開發語言 en;重新啟動後生效 |
| OCR | Vision(本機) | 繁中 + 英文,不連網 |
| Global hotkeys | Carbon `RegisterEventHotKey` | 不需輔助使用權限 |
| Launch at login | ServiceManagement `SMAppService` | |
| Build | Swift Package Manager | .app 由 `scripts/build-app.sh` 組裝(複製資源包 `*.bundle` 到 `Contents/Resources/`、`CFBundleIdentifier=com.sshot.app`、動態版號與 build 號、支援 `SSHOT_UNIVERSAL=1` 編譯 `arm64` + `x86_64` Universal Binary、`SSHOT_HARDENED_RUNTIME=1`、`SSHOT_REQUIRE_SIGNING=1`);`scripts/package-dmg.sh` 預設產出 Universal DMG 與 `SHA256SUMS.txt`;`scripts/render-cask.sh` 產生 Homebrew Cask;`.github/workflows/release.yml` 支援路線 A(固定自簽憑證「S-Shot Local Signing」)與路線 B(Developer ID + `notarytool` + `stapler` + `spctl`) |
| Test | XCTest (`swift test`) | 測 SShotCore / SShotRecordCore / SShotRecord(`SShotApp` 不測);覆蓋率 `swift test --enable-code-coverage` |
| Backend / DB / Deploy | 無(GitHub Releases 僅用於手動檢查更新與發佈) | 無背景網路存取(NFR-3);僅於手動點擊「檢查更新…」時查詢 GitHub Releases API(FR-77) |

## 3. Architecture

**核心原則(F-008)**:凡能不依賴 AppKit / ScreenCaptureKit / Carbon 表達的邏輯一律放 `SShotCore`(錄影的則放 `SShotRecordCore`);`SShotApp` 只做轉接(轉換座標、轉送事件、呼叫系統 API、繪製)。

### 模組依賴與隔離規則(F-013)
```
SShotCore  <──  SShotRecordCore  <──  SShotRecord  <──  SShotApp
   ^───────────────────────────────────────────────────────┘
```
- `SShotCore` 不得 import `SShotRecordCore` / `SShotRecord`(截圖不受錄影影響);`SShotRecordCore` 不得 import AppKit / AVFoundation / ScreenCaptureKit(純邏輯,可測);`SShotRecord` 依賴 `SShotRecordCore`;`SShotApp` 依賴三者,只接線。
- 機械檢查在 F-013 / F-014 ExecPlan §5 的 `isolation` acceptance 項。

### SShotCore(純邏輯,可單元測試)
| 檔案 | 內容 |
|------|------|
| `GeometryAndNaming.swift` | 選取矩形、點→像素、裁切、像素尺寸、視窗所屬螢幕;檔名與 (n) 衝突 |
| `Selection.swift` | `DisplayInfo` / `WindowInfo`(全域座標:左上原點、points);`SelectionStateMachine`(覆蓋層拖曳/Esc/視窗 hover/尺寸標示;F-010 調整狀態:`SelectionHandle`、`hitTest`、移動/縮放並限制在螢幕聯集、`confirm`、提示文字、座標標籤);`PixelColor`(像素 → sRGB HEX);`RegionComposer`(跨螢幕合成,混合縮放取最高) |
| `SelectionPresets.swift` | F-017(FR-61):`SelectionPreset`(自由 / 比例 / 固定解析度,`Codable`)、內建清單、自訂比例解析(`W:H`,以最大公因數化簡)、`sanitized` |
| `SelectionFit.swift` | F-017:比例鎖定與固定尺寸的幾何,結果一律落在輸出像素格線上(NFR-4)。縮放先由矩形涵蓋的顯示器決定、再取整,縮放只增不減(DEC-7);固定像素尺寸以「自洽候選」挑選(縮放 s 下的矩形所涵蓋顯示器最高縮放須等於 s),移動最少者優先 |
| `EdgeSnap.swift` | F-017(FR-63):`EdgeIndex`(凍結畫面的邊緣強度索引:兩個 `UInt8` 陣列,以 64 列為單位轉 RGBA、列區塊之間檢查取消;5K 約 29 MB、release 約 30 ms);`EdgeSnapper`(把各螢幕索引對到全域座標,半徑 6 pt)。`SelectionStateMachine.attachEdgeIndexes` 收到後才吸附,`bypassSnap`(Option)暫停;`SelectionFeatures`(`.presets`、`.edgeSnap`)預設為空,螢幕錄影的選取不啟用 |
| `Settings.swift` | `Settings`(格式、資料夾、快捷鍵、完成後動作、跳過標註、視窗陰影、標註偏好;F-014 起 `appearance`、`showsSystemShortcutWarnings`;F-021 起選填的 `scrollCaptureHotkey`,舊資料為 nil);舊版 JSON 相容解碼(缺欄位取預設);衝突快捷鍵偵測(`HotkeyConflicts.warning` 依開關決定是否回傳系統衝突提示;F-021 起與捲動截圖快捷鍵重複時回 `.duplicatesScrollCapture`);`AppAppearance`(跟隨系統/淺色/深色)、`AppLanguage`(跟隨系統/zh-Hant/en ↔ App 自己的 `AppleLanguages`) |
| `L10n.swift` | F-014:`L10n.tr(key, args…)` 從本 target 的 `Bundle.module` 取字;`L10n.plural(key, count)` 依 `<key>.one` / `<key>.other` 成對 key 選字(`%ld` 為數量);`L10n.bundle(language:)` 供測試直接查某語言的表 |
| `HotkeyRegistry.swift` | 快捷鍵註冊簿記、失敗回報、suspend/resume;`HotkeyBackend` 協定 |
| `Coordinator.swift` | `CaptureEngine`(select → capture)、`Countdown`、`CaptureCoordinator`、`OutputSession`(重試只補做失敗步驟)、`ScreenshotSaver`;`PreviewClipboard`(標註中即時同步剪貼簿,`status`/`refreshStatus` 依 `Clipboard.ownsContents` 判斷是否被取代;F-011 起 `release()` 不清除);`CaptureCoordinator.copy`(截圖即複製)/ `save`(卡片 Save,一律存檔,可帶標註) |
| `CaptureCards.swift` | F-011:`CaptureQueue`(待處理截圖,新到舊、id 不重用、編輯中狀態、截圖時間)、`CardStackLayout`(卡片尺寸、縮圖框、收合/展開版面、面板位置、懸停延遲)、`ImageThumbnail`、`QuitPrompt`;F-012:`PendingCapture.infoText`、`CaptureQueue.batchIDs`(略過編輯中)、`BatchBar`(標題列按鈕文字/停用)、`DiscardConfirmation`(3 秒二次確認)、`BatchSaveSummary`(全部儲存 HUD 內容)、展開版面含 28pt 標題列與每張 18pt 資訊列 |
| `Annotation.swift` | 標註模型與 payload、快照式撤銷/重做(add/replace/remove)、`AnnotationRenderer`、`Redaction`(馬賽克/模糊/純色,F-015)、`SpotlightLayer`(F-015:所有聚光燈合成一層暗化遮罩,以 transparency layer + `.clear` 取聯集)、`TextDrawing`、`ImageEncoder` |
| `Annotator.swift` | `AnnotatorKeymap`、`Zoom`、`DrawingSession`(畫布手勢 → 標註 / 文字放置 / OCR 框選;FR-29 選取、移動、縮放、刪除、改樣式、文字重編;FR-30 橡皮擦路徑取樣) |
| `AnnotationEditing.swift` | `AnnotationGeometry`(FR-29):命中測試、選取框、控制點、位移、縮放、`StyleChange` 套用 |
| `ToolbarItems.swift` | `AnnotatorToolbar`(FR-31):工具列順序、SF Symbol、中英名稱、快捷鍵(工具鍵取自 `AnnotatorKeymap.key(for:)`);`ToolbarLanguage` 保留 zh/en 成對文字(不進語系檔,DEC-7),F-014 起語言依 `Bundle.module.preferredLocalizations`(與實際取字語言一致);F-010 `toolGroups` 分組、`OptionBar`(情境選項列的標籤/選項/提示,含 OCR 模式) |
| `StatusPresentation.swift` | F-010 呈現模型:`AnnotatorStatus`(標題)、`ClipboardStatus`、`HUDKind`/`HUDContent`、`Hotkey.displayString`/`menuKeyEquivalent`、`CaptureMenu`(選單項目、延時秒數) |
| `TextRecognition.swift` | `TextRecognizer` 協定、`VisionTextRecognizer`、`OCRText`(區域、閱讀順序、合併) |；F-015:`OCRLanguages`(系統語言在前、英文最後)、`FallbackTextRecognizer`(accurate → fast,各 10 秒逾時,不等待不合作的辨識)、`OCRError.timedOut`
| `BarcodeScanning.swift` | F-015:`BarcodeScanner` 協定、`VisionBarcodeScanner`(只偵測 QR,本機);`QRPayload`(只有 `http` / `https` 且有 host 才是 `.link`,其餘僅能複製;閱讀順序、顯示截斷、`openableLink`) |
| `ImageOperations.swift` | F-015:`ImageOperation`(目前只有 `invert`)與 `ImageOperations.apply`(CIColorInvert,關閉色彩管理);操作存在 `AnnotationDocument` 快照內,與標註共用撤銷時間軸;輸出路徑(`OutputSession`、`PreviewClipboard`、`Coordinator.save`)皆帶 `imageOperations` |
| `PinGeometry.swift` | F-015:釘選視窗初始大小(原點數大小、超過螢幕 80% 縮小)、縮放範圍 10% ~ 800%、以錨點縮放的 frame、捏合 / 滾輪 / 步進係數 |
| `CaptureSoundPolicy.swift` | F-015:`CaptureEvent` 與 `shouldPlay`(只有截圖成功會播放);`Settings.playsCaptureSound` 預設關閉 |
| `ScrollFrameMatcher.swift` | F-021(FR-71,DEC-3 A):`ScrollFrame`(影格畫進固定格式的 8 位元灰階緩衝,不讀來源的 `bytesPerRow` / 位元組順序;建立時算好右側捲軸條上限(24 pt)以左最多 192 個取樣欄、每列的亮度與水平變化輪廓、哪些列有資訊;保留原影像供拼接);`ScrollFrameMatcher.match(previous:current:) -> ScrollMatch?`:頂端沒變的列 = 固定標頭(全部沒變 = 位移 0);以列輪廓排出最多 10 個候選位移(連同 ±1),先用 160 個探測列篩、再用全部有資訊的列驗證「吻合列比例」≥ 0.85;另一個相差 ≥ 2 列的位移比例差不到 0.05 時視為模稜兩可回 nil;空白畫面、重疊少於 `minimumOverlap`(內容高度 1/10,至少 32 列)也回 nil;位移後右側上限內不跟著內容走的欄 = 捲軸寬度。1600 × 2000 一對:debug 約 72 ms、release 約 2 ms |
| `ScrollStitcher.swift` | F-021(FR-71 / FR-72):依高度上限一次配置的 BGRA context(色彩空間取第一張;macOS 只提交寫到的頁面);第一張整張放入,之後只把位移 > 0 的底部新列接上並更新參考影格;≤ 0 為 `.unchanged`,對不上為 `.lost`(參考不變),到上限截斷為 `.reachedLimit`;`makeImage()` 放掉 context(避免 copy-on-write 多一份)並裁掉看過最寬的捲軸條 |
| `ScrollCapture.swift` | F-021:`ScrollCaptureLimits`(高度上限 30,000 px、影格間隔 50 ms)、`ScrollRegion.target`(選螢幕規則同錄影 FR-41,像素對齊同區域截圖、不取偶數)與 `isLargeEnough`(DEC-9:64 × 120 px)、`ScrollHotkeyConflicts`(捲動列的重複 / 系統衝突;`isScrollHotkey` 給錄影列反向判斷)、`ScrollCaptureSession`(idle → selecting → capturing → finishing → idle;忙碌時擋截圖與錄影;選取中再按快捷鍵無作用)、`ScrollHotkeyBook`(捲動截圖快捷鍵 id 101 與暫時的無修飾 Esc id 102;Esc 只在 capturing 註冊,由 `sync(phase)` 決定,所以每條結束路徑都會解除;suspend / resume 兩者一起) |
| `ImageImport.swift` | F-022(FR-75):`ImageImport.load(_:) throws -> CapturedImage`,只用 `CGImageSource` 讀檔、從不寫入;先讀檔頭屬性,`fits(pixelWidth:pixelHeight:)` 超過上限(任一邊 30,000 px、總像素 1.6 億)回 `ImageImportError.tooLarge` 且不解碼,讀不到回 `.unreadable`;只取第一格;方向不是 1 時以 `kCGImageSourceCreateThumbnailWithTransform` + `FromImageAlways` + `MaxPixelSize` = 長邊解出轉正後的完整影像(不用內嵌縮圖);`normalized(_:)`:RGB、每色版 8 位元、32 bpp 且 alpha 排列可直接用的影像原樣回傳,其餘(灰階、CMYK、16 位元、浮點)重繪成 sRGB 8 位元 premultiplied RGBA;`scale(dpiWidth:dpiHeight:)`:144 ± 1 → 2、216 ± 1 → 3、其他 → 1(PNG 以每公尺像素數存放,所以有容差)。`CaptureCards.swift` 的 `PendingCapture.sourceName` 記得來源檔名(隨卡片移除消失),`AnnotatorStatus.title(fileName:...)` 產生含檔名的視窗標題 |
| `UpdateChecker.swift` | F-023(FR-77):`SemanticVersion`(嚴格 `major.minor.patch` 解析與比較)、`AppVersion`(從 `Info.plist` 讀 `CFBundleShortVersionString`,供 `CoreInfo.version` 共用)、`GitHubReleaseParser`(排除 draft/prerelease、強制驗證 `https://github.com/hahaicanfly/S-Shot/releases/...`)、`UpdateChecker` + `UpdateCheckClient` 協定(僅於手動觸發時查詢) |
| `PermissionWatcher.swift` | 授權輪詢(可注入時鐘) |
| `RecentCaptures.swift` | 最近 5 筆截圖與儲存 |

### SShotRecordCore(錄影純邏輯,F-013,依賴 SShotCore)
| 檔案 | 內容 |
|------|------|
| `RecordingSession.swift` | `RecordingPhase`(idle → selecting → starting → recording ⇄ paused → stopping)與 `RecordingSession` 狀態機;選區中再按錄影快捷鍵無作用(DEC-14) |
| `RecordingRegion.swift` | 選區夾到中心點所在螢幕、像素尺寸取偶數(`RecordingTarget`) |
| `RecordingControls.swift` | `RecordingClock`(計時,扣除暫停)、`RecordingControlsLayout`(控制列位置:區域下方 → 上方 → 全螢幕底部) |
| `GIFTiming.swift` | `GIFFrameRate`(10/20/50)、`GIFSchedule`(影格時間點、延遲 1/100 秒;`frameTimes(range:)` 為剪輯範圍的取樣時間) |
| `TrimRange.swift` | F-020 剪輯範圍(夾取、最短 0.2 秒、1/600 秒格線、`isFull`、`timeText`) |
| `GIFDelayMerger.swift` | F-020 `GIFRunBuilder` / `GIFDelayMerger`:相同的連續影格合併成一格並延長延遲,總延遲守恆、單格不超過 65535 cs |
| `StaleTempSelector.swift` | F-020 `TempFileName`(暫存檔命名單一來源)、`StaleTempSelector`:啟動清理只選嚴格符合命名、一般檔案、非符號連結、超過 1 小時者(`.appTemp`:`S-Shot-<UUID>.mp4/gif`;`.saveFolder`:`.S-Shot-<UUID>.partial`) |
| `RecordingSettings.swift` | `RecordingSettings`(快捷鍵、游標、點擊標示、30/60 fps、紅框、GIF 預設 fps/尺寸/循環)、獨立 key `sshot.recording.v1` 的 `RecordingSettingsStore`、`RecordingHotkeyConflicts`(與截圖快捷鍵雙向重複提示) |
| `RecordingCards.swift` | `PendingRecording` / `RecordingQueue`、`MixedCards`(截圖與錄影小卡混合排序、批次與結束確認文字) |
| `RecordingNaming.swift` | 錄影檔名、`RecordingText`(時長與資訊列文字) |
| `L10n.swift` | 本 target 的取字(同上) |

### SShotRecord(錄影系統轉接,F-013,依賴 SShotRecordCore)
| 檔案 | 內容 |
|------|------|
| `ScreenRecorder.swift` | 一個 `SCStream` 多個 `SCRecordingOutput` 片段(pause = 移除輸出、resume = 再加入);排除 S-Shot 自身視窗;游標/點擊/影格率;逾時保護 |
| `ClipJoiner.swift` / `ClipMedia.swift` | 暫停片段接合成單一 MP4(跳過讀不出的片段);`GIFExporter`(`AVAssetReader` 依序解碼一次,背景、進度、可取消、LoopCount;`range` 只輸出剪輯範圍,reader 從起點讀取,第一格為起點當下的畫面;相同影格合併為較長延遲,先比對來源影格再比對像素) |
| `AtomicFileWriter.swift` | F-020 不覆蓋輸出:先寫同資料夾的隱藏暫存檔(`.S-Shot-<UUID>.partial`;系統暫存目錄則用 `S-Shot-<UUID>.<ext>`),成功後以 `renamex_np(RENAME_EXCL)` 換名,目的檔已存在即失敗;換名時被佔用最多重取名 20 次,失敗、取消都不留暫存檔 |
| `ClipTrimmer.swift` | F-020 剪輯 MP4:整段為直接複製,否則 `AVAssetExportSession`(HighestQuality 重新編碼,時間範圍夾到實際片長),經 `AtomicFileWriter` 暫存換名 |
| `TrimTimelineView.swift` | F-020 時間軸:兩個把手與播放頭,滑鼠拖曳、方向鍵微調(Option 為終點、Shift 為 1 秒)、輔助功能數值 |
| `RecordingTempCleaner.swift` | F-020 啟動清理:依掃描清單列出目錄(不遞迴),只刪 `StaleTempSelector` 選出的檔案,單一失敗不影響其他 |
| `RecordingIndicator.swift` | 區域紅框視窗(`ScreenSpace` 座標轉換) |
| `RecordingControlBar.swift` | 可拖曳的控制列(時間、暫停/繼續、結束),不入鏡 |
| `RecordingEditorWindow.swift` | 錄影編輯視窗:播放預覽、剪輯時間軸與「設為起點 / 終點 / 重設」(範圍只在視窗開著時存在,預覽在範圍內循環)、fps 分段按鈕、存成 GIF / MP4(兩者套用同一範圍;MP4 整段時複製原檔)、進度與取消 |
| `ScrollFrameSource.swift` | F-021(DEC-4 B):actor,每張影格是整個螢幕的 `SCScreenshotManager` 截圖(不含游標、排除整個 S-Shot App)再以 `RegionComposer` 依區域截圖同一方式裁切,所以沒捲動時輸出等同區域截圖;一張接一張、間隔至少 50 ms(不積壓);拼接在 actor 內做,每張之後更新面板;每張前檢查螢幕錄製權限。不用 `SCStream`:探測 2 顯示串流影格與截圖約 6% 像素差 1,且沒有設定能對齊 |
| `ScrollCaptureFlow.swift` | F-021:`ScrollCaptureController`(即時選區 → `ScrollRegion.target` → 最小尺寸 → `RecordingIndicator` 外框與面板 → 拼接 → `onCaptured`);完成、快捷鍵再按、上限、取消 / Esc、失敗、權限收回全部經過 `end(_:image:)`,並以 `onPhaseChange` 通知 `HotkeyManager.syncScroll`;generation 擋掉遲到結果 |
| `ScrollCapturePanel.swift` | F-021:borderless 非啟用面板(不會成為 key,被捲動的 App 保持前景)顯示高度、狀態(「往下捲動以加入內容」/「對不上,請往回捲一點」)、完成、取消;按鈕第一下就有作用;寬度依目前語言最長的文字計算 |
| `L10n.swift` | 本 target 的取字 |

### 本地化架構(F-014)
- 每個 target(SShotCore / SShotRecordCore / SShotRecord / SShotApp)有自己的 Resources 資料夾(en.lproj 與 zh-Hant.lproj 內各一份 `Localizable.strings`),`Package.swift` 設 `defaultLocalization: "en"` 並以 `resources: [.process("Resources")]` 宣告;各 target 各自的 `L10n`(`Bundle.module`)取字,不跨模組取字。
- key 為語意名稱(例如 `settings.tab.general`);單複數用成對 `.one` / `.other` key,由程式選擇;格式參數(`%lld`、`%@`)中英文必須一致。原始碼的 Swift 字串常值不含中文(ExecPlan F-014 §5 `no-cjk-literals`,標註工具列 `ToolbarItems.swift` 除外)。
- `scripts/build-app.sh` 把各 target 的資源包複製到 `Contents/Resources/`(`Bundle.module` 只在此處找得到),Info.plist 宣告 `CFBundleDevelopmentRegion=en` 與 `CFBundleLocalizations`(en、zh-Hant),英文為後備;系統語言 zh-TW / zh-HK 顯示繁中,其他(含簡體中文)顯示英文。
- 語言切換:寫入 App 自己的 `AppleLanguages` default(選「跟隨系統」則刪除),下次啟動生效,「立即重新啟動」走一般結束流程。外觀:`NSApp.appearance`,啟動與變更時套用,立即生效。
- `LocalizationTests`(各 target)檢查 en / zh-Hant 的 key 集合與格式參數一致;`LocalizedCountTests` 明確查 en 表驗證英文單複數。`swift test` 依系統語言取字(本機為 zh-Hant),所以既有中文期望值不變。

### SShotApp(系統轉接層)
| 檔案 | 內容 |
|------|------|
| `SCKEngine.swift` | `CaptureEngine` 實作:區域模式先凍結所有螢幕再顯示覆蓋層;全螢幕/視窗擷取(排除 `CaptureExclusions` 的視窗,即卡片面板);`SystemClipboard` |
| `Overlay.swift` | 每個螢幕一個覆蓋視窗,事件以全域座標送入 `SelectionStateMachine`;凍結畫面、尺寸標示、放大鏡 + 座標/色碼、調整把手與游標、`HintBar`(提示 + 「截取」鈕,跟隨游標所在螢幕;F-017:截圖區域模式另有「比例」選單、寬 / 高欄位、「鎖定目前比例」鈕;吸附線;邊緣索引於覆蓋層出現後以背景工作建立) |
| `HotkeyManager.swift` | `CarbonHotkeyBackend` + 把觸發轉給 AppDelegate;F-021 以 `ScrollHotkeyBook` 註冊捲動截圖快捷鍵與暫時的 Esc(`applyScroll`、`syncScroll`,suspend / resume 一併處理) |
| `AnnotationWindow.swift` | 畫布(縮放的 NSScrollView,外框陰影)、分組工具列 + 情境選項列(`SwatchButton`、系統取色器)、底部狀態列(剪貼簿狀態每秒輪詢、縮放)、文字輸入框、OCR 呼叫 |
| `SettingsWindow.swift` | `SettingsTabsController`(工具列分頁;F-014 起視窗固定大小 = 所有分頁最大 fittingSize、標題「設定」、切換分頁不改大小)+ 四個 SwiftUI 分頁(一般 / 截圖 / 錄影 / 快捷鍵)共用 `@Observable SettingsModel`(只合併自己編輯的欄位存回)、快捷鍵錄製、開機自啟、外觀與語言選擇(`LanguagePreference` 寫 `AppleLanguages`)、系統衝突提示開關 |
| `RecordingFlow.swift` | F-013:`RecordingController`(⌥⇧5 / 選單 開始、暫停、繼續、結束;序列化佇列;結束時接合片段;失敗時各片段保留為小卡) |
| `L10n.swift` | 本 target 的取字 |
| `CardStack.swift` | F-011:`CardStackController`(非啟用浮動面板、收合堆疊/展開捲動列、懸停延遲)、`CardView`(縮圖、Edit/Save/✕、編輯中;F-012 展開時資訊列)、`CaptureExclusions`;F-012:`BatchHeaderView`(固定在捲動列上方,不隨列表捲動)與二次確認計時 |
| `PinWindow.swift` | F-015:`PinWindowController`(App 持有的無邊框 `.floating` NSPanel,跨桌面 / 全螢幕輔助;捏合、⌥/⌘+滾輪、⌘+ ⌘- ⌘0、右鍵複製 / 儲存 / 關閉、Esc / 雙擊關閉);入口為卡片圖釘與標註視窗工具列 |
| `QRResultPanel.swift` | F-015:QR 結果視窗(複製、複製辨識文字、開啟連結…);開啟前再確認,全 App 唯一的外部網址開啟點(權限設定連結除外) |
| `CaptureSound.swift` | F-015:專用序列佇列上的預熱 `AVAudioPlayer`(不用 `NSSound`);音檔 `capture-shutter.wav` 由 `scripts/gen-capture-sound.py` 合成 |
| `HUD.swift` | 非啟用浮動提示(`HUDContent`:圖示、存檔縮圖、淡入淡出) |
| `Theme.swift` | 間距 4/8/12/16、面板圓角、品牌藍(僅用於 S-Shot 自繪的選取框/把手);控制項跟隨系統強調色 |
| `UpdateCheckFlow.swift` | F-023(FR-77):`URLSessionUpdateClient`(使用 `.ephemeral` session、禁快取、禁 Cookie、10 秒逾時)與 `UpdateCheckController`(防重入、`NSAlert` 顯示新版本/已是最新/錯誤) |
| `AppDelegate.swift` | F-011 佇列流程(截圖 → 佇列 + 複製 + 卡片;每張卡片各自的標註視窗;Edit/Save/✕;F-012 全部儲存/全部捨棄;結束確認與全部儲存;`addRecent` 共用;F-013 錄影接線、截圖與錄影混合卡片;F-014 啟動時套用外觀、`relaunch()`;F-022 `openImages(_:)`(背景 `Task.detached` 讀檔、`isFileURL` 過濾、失敗彙整成一個 HUD、每個檔案一張卡片並立刻開標註視窗、`cascadeTopLeft` 錯開)、`showAnnotator` 對有 `sourceName` 的卡片不建立預覽剪貼簿(`preview` 為 Optional)、選單「開啟圖片…」、`application(_:open:)` 與啟動完成前的暫存佇列;F-021 截圖與捲動截圖共用 `deliver(_:)`(音效 → 跳過標註 → 卡片),截圖、錄影、捲動截圖互斥,捲動截圖選單項目與快捷鍵重新套用;F-023 選單「檢查更新…」與 `UpdateCheckController` 串接)、選單列(SF Symbol、快捷鍵顯示)、延時選單(頂部秒數選擇)與倒數、權限流程與一鍵重開、最近截圖選單、輸出流程 |

### 擷取流程
```
快捷鍵 / 選單 → CaptureCoordinator.capture(mode, delay)
  → engine.select(mode)         區域:凍結所有螢幕 → 覆蓋層拖曳 → 調整 → Enter/雙擊/截取 → .region(全域 rect)
                                視窗:覆蓋層 hover → .window(id);全螢幕:游標所在螢幕
  → [delay > 0] Countdown(選單列圖示倒數)→ engine.capture(target, fresh: true)
  → [delay = 0] engine.capture(target, fresh: false)(區域沿用凍結畫面)
  → 跳過標註 ? OutputSession.complete([])
            : CaptureQueue.add + copy → 預覽卡片 ─ Edit → 標註視窗 → OutputSession.complete(annotations, copy: false) → 移除卡片
                                             ├ Save → CaptureCoordinator.save → 移除卡片
                                             ├ ✕ → 移除卡片
                                             └ 展開標題列(F-012)─ 全部儲存 → batchIDs 逐張 save(遇錯停止)/ 全部捨棄(二次確認)→ 移除 batchIDs
```

### 捲動截圖流程(F-021 第 1 階段)
```
選單「捲動截圖」/ 捲動截圖快捷鍵(預設未設)→ ScrollCaptureSession.toggle(othersBusy: 截圖覆蓋層 / 錄影選取或錄影中)
  → 即時覆蓋層選區(不凍結、無預設與吸附)→ ScrollRegion.target(單一螢幕、區域截圖的像素格)→ 小於 64 × 120 px 則 HUD 後取消
  → 外框 + 面板 → capturing(註冊暫時的 Esc)→ ScrollFrameSource 迴圈:整螢幕截圖 → RegionComposer 裁切 → ScrollFrame
       → ScrollStitcher.add:位移 > 0 接底部新列 / ≤ 0 不加 / 對不上顯示「請往回捲一點」/ 30,000 px 自動完成
  → 完成(面板、快捷鍵再按)/ 上限 → finishing(解除 Esc)→ makeImage → AppDelegate.deliver(_:)(音效、跳過標註或卡片 + 剪貼簿)
  → 取消 / Esc / 失敗 / 權限收回 → 不輸出;一律經 end(_:image:) 回到 idle
```

### 開啟圖片檔流程(F-022)
```
選單「開啟圖片…」(NSApp.activate → NSOpenPanel,.image,可多選)/ Finder 打開檔案的應用程式 / 拖到 Finder 裡的 App 圖示(或自行加到 Dock 的圖示)→ application(_:open:)
  → 啟動完成前收到的 URL 先進 queuedOpenURLs,applicationDidFinishLaunching 結束後才處理
  → AppDelegate.openImages:只收 isFileURL → 逐一 Task.detached { ImageImport.load } → 回主執行緒
  → 成功:CaptureQueue.add(_, sourceName:) + editCapture(不播音效、不套用跳過標註、不複製到剪貼簿)→ 標註視窗(標題「檔名 — 寬 × 高」)
         → 完成:OutputSession.complete(…, copy: true)(依完成後動作存新檔或複製);取消:卡片保留
  → 失敗:彙整成一個 HUD(檔名 + 原因:不是可讀取的圖片 / 太大)
```
原始檔唯讀:整個流程沒有以開啟的 URL 為目標的寫入、移動或刪除;輸出一律是新檔(`OutputSession` 只會覆蓋自己存過的檔)。Info.plist(`scripts/build-app.sh`)宣告 `CFBundleDocumentTypes`:`LSItemContentTypes = [public.image]`、`CFBundleTypeRole = Viewer`、`LSHandlerRank = Alternate`,所以 S-Shot 出現在「打開檔案的應用程式」但不會成為預設程式。

### 座標系
- 全域:`CGDisplayBounds` 空間,左上原點,points。覆蓋層 view 為 flipped,`global = local + display.bounds.origin`。
- 標註:影像像素,左上原點;線寬、字級以 pt 表示,渲染時乘以擷取 scale。

## 4. Testing Strategy
TDD:先紅後綠;重構前先補特性化測試。`swift test`(三個測試 target)必須全綠,SShotCore 行覆蓋率 ≥ 80%(F-008 結束時 96%;F-010 結束時 213 個測試;F-011 結束時 234 個;F-012 結束時 249 個;F-014 步驟 5 後 SShotCore 265 + SShotRecordCore 72 + SShotRecord 14;F-021 步驟 8 後 SShotCore 453 + SShotRecordCore 109 + SShotRecord 50;F-022 步驟 2 後 SShotCore 468;F-023 步驟 3 後 SShotCore 477 + SShotRecordCore 109 + SShotRecord 50)。系統整合以 `docs/specs/MANUAL-CHECKLIST.md` 手動驗證,清單標示哪些項目的邏輯已由單元測試覆蓋。

## 5. Known Limitations
- 簽章與公證(F-023):路線 A 採用固定自簽憑證「S-Shot Local Signing」發佈,雖可跨版本保留螢幕錄製權限,但無 Apple 公證時首次開啟仍需於系統設定「仍要打開」或移除 quarantine,且未經公證時 `SMAppService` 開機自啟可能受限;CI 已預留路線 B(`notarytool` / `stapler`)掛鉤待日後填入 Apple Secrets 啟用。本機未建立憑證而退回 ad-hoc 簽章時,每次重編螢幕錄製權限仍可能失效。
- 更新機制:僅支援手動「檢查更新…」開啟 GitHub Releases 下載頁或透過 Homebrew 升級,不含背景自動更新(Spec §5)。
- 區域模式需先擷取所有螢幕,多螢幕時開啟覆蓋層的延遲較高(NFR-2 需手動驗證)。
- 錄影不錄聲音、不支援視窗錄影與跨螢幕錄影、在影片上標註;剪輯只有起訖點(FR-64~65),小卡 Save 與「全部儲存」不套用範圍(DEC-1);GIF 與 MP4 輸出都在存檔資料夾內暫存後原子換名(FR-66),啟動時清除當機殘留的暫存檔(FR-67);GIF 相同影格合併(FR-68),在 30 fps 影片上選 50 fps 會得到最多 30 個不同影格、總長不變。
- 錄影排除 S-Shot 自身視窗:找不到 App 時的備援過濾只排除開始時已存在的視窗(F-013 v3 審查 W1)。
- 捲動截圖只做第 1 階段:只支援手動往下捲、單一螢幕;不做自動捲動、往回捲超出重疊範圍後重新對齊、底部固定橫幅與固定側邊欄、影片與動畫區域、橫向捲動(Spec §5)。捲動截圖進行中以 Carbon 暫時註冊無修飾的 Esc,這段期間其他 App 收不到 Esc(結束即解除)。捲動截圖排除所有 S-Shot 視窗(含釘選圖片),區域截圖只排除卡片,所以選區內有釘選圖片時兩者輸出不同。每張影格是一次整螢幕截圖(本機 3456 × 2234 約 26 ms),5K 螢幕的實際影格率待實機確認(MANUAL-CHECKLIST #F21-10)。已知限制(F-021 code review):選區中會變動的部分不到 20% 時視為沒動,面板不顯示「對不上」(例如選區大半是靜止的工具列);右側 24 pt 內不跟著內容走的浮動元素(例如「回到頂端」按鈕)會被當成捲軸條,整張長圖右側被裁掉同樣寬度。
- 開啟圖片檔(F-022):每側 ≤ 30,000 px 且總像素 ≤ 1.6 億,接近上限的圖(約 640 MB 加轉換副本)編輯時的記憶體與流暢度只實測過編碼、未實測編輯;只取多影格 / 多頁檔的第一格,不支援 PDF、SVG 等向量或文件格式;縮放比只認 144 / 216 DPI(± 1),其他一律 1;⌘O 只在選單展開時有效;Finder 看不到 S-Shot 時需先開一次 App,仍看不到再執行 `lsregister -f build/S-Shot.app`;冷啟動開檔的訊息順序以不依賴順序的暫存佇列處理,尚待實機確認(MANUAL-CHECKLIST #F22-4)。
- 螢幕鎖定且顯示器休眠時 ScreenCaptureKit 回傳 0 個螢幕,真實錄影整合測試會略過。
- 語言切換需重新啟動;系統提供的文字(權限對話框、系統錯誤描述)不隨 App 語言。
- 錄影控制列寬度依目前語言的最長狀態自動計算(最小 236 pt);英文介面在其他固定寬度處(卡片按鈕、快捷鍵列標題)是否截斷需實機確認(MANUAL-CHECKLIST F-014 項目)。
