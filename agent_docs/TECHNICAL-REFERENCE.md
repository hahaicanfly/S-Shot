# S-Shot — Technical Reference

> AI agent 技術百科。架構大改後同步更新。最後更新:2026-10-29(F-012 / Spec v1.4)。

## 1. Project Overview
**Core mission**: macOS 選單列截圖 App —— 區域(可跨螢幕)/全螢幕/視窗截圖、延時截圖、標註(畫筆、箭頭、矩形、橢圓、螢光筆、編號、文字、馬賽克/模糊)、OCR,完成後依設定複製到剪貼簿及/或存檔。
**Spec**: `docs/specs/SPEC-sshot.md` v1.3(FR-/NFR- 編號為測試追溯依據)。
**Current version**: 1.0.0 bundle 版本(功能對應 Spec v1.4;ExecPlan F-006 → F-007 → F-008 → F-010 → F-011 → F-012;bundle 版本尚未隨 F-010~F-012 調整)

## 2. Tech Stack
| Layer | Technology | Notes |
|------|------|------|
| Language | Swift 6.4,兩個 target 皆 Swift 6 language mode | Xcode 27 |
| UI | AppKit + SwiftUI | 選單列 App (LSUIElement) |
| Capture | ScreenCaptureKit | macOS 14+ |
| OCR | Vision(本機) | 繁中 + 英文,不連網 |
| Global hotkeys | Carbon `RegisterEventHotKey` | 不需輔助使用權限 |
| Launch at login | ServiceManagement `SMAppService` | |
| Build | Swift Package Manager | .app 由 `scripts/build-app.sh` 組裝;以本機自簽憑證「S-Shot Local Signing」簽章(首次先執行 `scripts/create-signing-cert.sh`),designated requirement 固定,重新打包不需重新授權螢幕錄製;找不到憑證時退回 ad-hoc |
| Test | XCTest (`swift test`) | 只測 SShotCore;覆蓋率 `swift test --enable-code-coverage` |
| Backend / DB / Deploy | 無 | 不連網 (NFR-3) |

## 3. Architecture

**核心原則(F-008)**:凡能不依賴 AppKit / ScreenCaptureKit / Carbon 表達的邏輯一律放 `SShotCore`;`SShotApp` 只做轉接(轉換座標、轉送事件、呼叫系統 API、繪製)。

### SShotCore(純邏輯,可單元測試)
| 檔案 | 內容 |
|------|------|
| `GeometryAndNaming.swift` | 選取矩形、點→像素、裁切、像素尺寸、視窗所屬螢幕;檔名與 (n) 衝突 |
| `Selection.swift` | `DisplayInfo` / `WindowInfo`(全域座標:左上原點、points);`SelectionStateMachine`(覆蓋層拖曳/Esc/視窗 hover/尺寸標示;F-010 調整狀態:`SelectionHandle`、`hitTest`、移動/縮放並限制在螢幕聯集、`confirm`、提示文字、座標標籤);`PixelColor`(像素 → sRGB HEX);`RegionComposer`(跨螢幕合成,混合縮放取最高) |
| `Settings.swift` | `Settings`(格式、資料夾、快捷鍵、完成後動作、跳過標註、視窗陰影、標註偏好);舊版 JSON 相容解碼;衝突/保留快捷鍵偵測 |
| `HotkeyRegistry.swift` | 快捷鍵註冊簿記、失敗回報、suspend/resume;`HotkeyBackend` 協定 |
| `Coordinator.swift` | `CaptureEngine`(select → capture)、`Countdown`、`CaptureCoordinator`、`OutputSession`(重試只補做失敗步驟)、`ScreenshotSaver`;`PreviewClipboard`(標註中即時同步剪貼簿,`status`/`refreshStatus` 依 `Clipboard.ownsContents` 判斷是否被取代;F-011 起 `release()` 不清除);`CaptureCoordinator.copy`(截圖即複製)/ `save`(卡片 Save,一律存檔,可帶標註) |
| `CaptureCards.swift` | F-011:`CaptureQueue`(待處理截圖,新到舊、id 不重用、編輯中狀態、截圖時間)、`CardStackLayout`(卡片尺寸、縮圖框、收合/展開版面、面板位置、懸停延遲)、`ImageThumbnail`、`QuitPrompt`;F-012:`PendingCapture.infoText`、`CaptureQueue.batchIDs`(略過編輯中)、`BatchBar`(標題列按鈕文字/停用)、`DiscardConfirmation`(3 秒二次確認)、`BatchSaveSummary`(全部儲存 HUD 內容)、展開版面含 28pt 標題列與每張 18pt 資訊列 |
| `Annotation.swift` | 標註模型與 payload、快照式撤銷/重做(add/replace/remove)、`AnnotationRenderer`、`Redaction`(馬賽克/模糊)、`TextDrawing`、`ImageEncoder` |
| `Annotator.swift` | `AnnotatorKeymap`、`Zoom`、`DrawingSession`(畫布手勢 → 標註 / 文字放置 / OCR 框選;FR-29 選取、移動、縮放、刪除、改樣式、文字重編;FR-30 橡皮擦路徑取樣) |
| `AnnotationEditing.swift` | `AnnotationGeometry`(FR-29):命中測試、選取框、控制點、位移、縮放、`StyleChange` 套用 |
| `ToolbarItems.swift` | `AnnotatorToolbar`(FR-31):工具列順序、SF Symbol、中英名稱、快捷鍵(工具鍵取自 `AnnotatorKeymap.key(for:)`);`ToolbarLanguage` 依第一偏好語言;F-010 `toolGroups` 分組、`OptionBar`(情境選項列的標籤/選項/提示,含 OCR 模式) |
| `StatusPresentation.swift` | F-010 呈現模型:`AnnotatorStatus`(標題)、`ClipboardStatus`、`HUDKind`/`HUDContent`、`Hotkey.displayString`/`menuKeyEquivalent`、`CaptureMenu`(選單項目、延時秒數) |
| `TextRecognition.swift` | `TextRecognizer` 協定、`VisionTextRecognizer`、`OCRText`(區域、閱讀順序、合併) |
| `PermissionWatcher.swift` | 授權輪詢(可注入時鐘) |
| `RecentCaptures.swift` | 最近 5 筆截圖與儲存 |

### SShotApp(系統轉接層)
| 檔案 | 內容 |
|------|------|
| `SCKEngine.swift` | `CaptureEngine` 實作:區域模式先凍結所有螢幕再顯示覆蓋層;全螢幕/視窗擷取(排除 `CaptureExclusions` 的視窗,即卡片面板);`SystemClipboard` |
| `Overlay.swift` | 每個螢幕一個覆蓋視窗,事件以全域座標送入 `SelectionStateMachine`;凍結畫面、尺寸標示、放大鏡 + 座標/色碼、調整把手與游標、`HintBar`(提示 + 「截取」鈕,跟隨游標所在螢幕) |
| `HotkeyManager.swift` | `CarbonHotkeyBackend` + 把觸發轉給 AppDelegate |
| `AnnotationWindow.swift` | 畫布(縮放的 NSScrollView,外框陰影)、分組工具列 + 情境選項列(`SwatchButton`、系統取色器)、底部狀態列(剪貼簿狀態每秒輪詢、縮放)、文字輸入框、OCR 呼叫 |
| `SettingsWindow.swift` | `SettingsTabsController`(工具列分頁,視窗高度隨內容)+ 三個 SwiftUI 分頁共用 `@Observable SettingsModel`(只合併自己編輯的欄位存回)、快捷鍵錄製、開機自啟 |
| `CardStack.swift` | F-011:`CardStackController`(非啟用浮動面板、收合堆疊/展開捲動列、懸停延遲)、`CardView`(縮圖、Edit/Save/✕、編輯中;F-012 展開時資訊列)、`CaptureExclusions`;F-012:`BatchHeaderView`(固定在捲動列上方,不隨列表捲動)與二次確認計時 |
| `HUD.swift` | 非啟用浮動提示(`HUDContent`:圖示、存檔縮圖、淡入淡出) |
| `Theme.swift` | 間距 4/8/12/16、面板圓角、品牌藍(僅用於 S-Shot 自繪的選取框/把手);控制項跟隨系統強調色 |
| `AppDelegate.swift` | F-011 佇列流程(截圖 → 佇列 + 複製 + 卡片;每張卡片各自的標註視窗;Edit/Save/✕;F-012 全部儲存/全部捨棄;結束確認與全部儲存;`addRecent` 共用)、選單列(SF Symbol、快捷鍵顯示)、延時選單(頂部秒數選擇)與倒數、權限流程與一鍵重開、最近截圖選單、輸出流程 |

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

### 座標系
- 全域:`CGDisplayBounds` 空間,左上原點,points。覆蓋層 view 為 flipped,`global = local + display.bounds.origin`。
- 標註:影像像素,左上原點;線寬、字級以 pt 表示,渲染時乘以擷取 scale。

## 4. Testing Strategy
TDD:先紅後綠;重構前先補特性化測試。`swift test` 必須全綠,SShotCore 行覆蓋率 ≥ 80%(F-008 結束時 96%;F-010 結束時 213 個測試;F-011 結束時 234 個;F-012 結束時 249 個)。系統整合以 `docs/specs/MANUAL-CHECKLIST.md` 手動驗證,清單標示哪些項目的邏輯已由單元測試覆蓋。

## 5. Known Limitations
- ad-hoc 簽章:每次重新打包,螢幕錄製權限可能需重新授權;開機自啟在未正式簽章時可能無法註冊。
- 區域模式需先擷取所有螢幕,多螢幕時開啟覆蓋層的延遲較高(NFR-2 需手動驗證)。
- 錄影 / GIF 未支援(⌥⇧5 保留)。
